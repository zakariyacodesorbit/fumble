import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fumble/core/theme/colors.dart';
import 'package:fumble/data/models/connection.dart';
import 'package:fumble/data/repositories/wait2_preset_share_repository.dart';
import 'package:fumble/services/network/network_guard.dart';
import 'package:fumble/state/providers/app_providers.dart';
import 'package:fumble/utils/app_assets.dart';
import 'package:fumble/utils/constant.dart';
import 'package:fumble/utils/style.dart';
import 'package:fumble/view/widgets/extention/int_extension.dart';
import 'package:fumble/view/widgets/extention/string_extension.dart';
import 'package:fumble/view/widgets/feedback/custom_snackbar.dart';
import 'package:fumble/view/widgets/layout/profile_avatar.dart';

/// Opens the connection picker. [onShare] runs when the person taps share.
Future<void> showShareWithFumbleSheet({
  required BuildContext context,
  required String title,
  required Future<void> Function(Connection connection) onShare,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: AppColors.background.withValues(alpha: 0.78),
    builder: (dialogContext) => _Wait2ShareAdventureDialog(
      title: title,
      onShare: onShare,
    ),
  );
}

class _Wait2ShareAdventureDialog extends ConsumerStatefulWidget {
  const _Wait2ShareAdventureDialog({
    required this.title,
    required this.onShare,
  });

  final String title;
  final Future<void> Function(Connection connection) onShare;

  @override
  ConsumerState<_Wait2ShareAdventureDialog> createState() =>
      _Wait2ShareAdventureDialogState();
}

class _Wait2ShareAdventureDialogState
    extends ConsumerState<_Wait2ShareAdventureDialog> {
  String? _selectedPeerUid;
  var _sharing = false;
  String? _copiedForName;

  Future<void> _share(Connection connection) async {
    if (_sharing) return;
    if (!await NetworkGuard.ensureOnline()) return;

    final me = ref.read(currentUserProfileProvider).valueOrNull;
    final uid = ref.read(authServiceProvider).currentUser?.uid;
    if (me == null || uid == null) {
      showAppToast(AppConstant.pleaseSignInAgain, isError: true);
      return;
    }

    setState(() {
      _sharing = true;
      _copiedForName = null;
    });
    try {
      await widget.onShare(connection);

      final clipboardText = AppConstant.wait2ShareClipboardMessage(
        presetTitle: widget.title,
        recipientName: connection.name,
      );
      await Clipboard.setData(ClipboardData(text: clipboardText));

      if (!mounted) return;
      setState(() {
        _sharing = false;
        _copiedForName = connection.name;
      });
      showAppToast(AppConstant.wait2ShareLinkCopied(connection.name));
    } on Wait2PresetShareException catch (e) {
      if (!mounted) return;
      setState(() => _sharing = false);
      showAppToast(e.message, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _sharing = false);
      showAppToast(AppConstant.somethingWrong, isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final connectionsAsync = ref.watch(connectionsProvider);
    final connections =
        connectionsAsync.valueOrNull ?? const <Connection>[];
    final loading = connectionsAsync.isLoading && connections.isEmpty;

    Connection? selected;
    for (final c in connections) {
      if (c.peerUid == _selectedPeerUid) {
        selected = c;
        break;
      }
    }

    final ctaLabel = selected == null
        ? AppConstant.pickAFumble
        : AppConstant.shareWithName(selected.name);

    return Dialog(
      backgroundColor: AppColors.clear,
      insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.78,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: AppConstant.shareYourAdventure.toText(
                        color: AppColors.textPrimary,
                        fontSize: 16,
                        fontWeight: AppStyle.w700,
                        letterSpacing: 0.6,
                        maxLine: 2,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      onPressed: _sharing
                          ? null
                          : () => Navigator.of(context).maybePop(),
                      icon: const Icon(
                        Icons.close,
                        size: 20,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                6.height,
                AppConstant.wait2ShareAdventureHint(widget.title).toText(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                  fontWeight: AppStyle.w400,
                  lineHeight: 1.35,
                ),
                14.height,
                Flexible(
                  child: loading
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.primaryMuted,
                            ),
                          ),
                        )
                      : connections.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.symmetric(vertical: 28),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AppConstant.connectionsEmptyTitle.toText(
                                    color: AppColors.textPrimary,
                                    fontSize: 15,
                                    fontWeight: AppStyle.w600,
                                    textAlign: TextAlign.center,
                                  ),
                                  6.height,
                                  AppConstant.connectionsEmptyBody.toText(
                                    color: AppColors.textSecondary,
                                    fontSize: 13,
                                    fontWeight: AppStyle.w400,
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                              ),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              itemCount: connections.length,
                              separatorBuilder: (_, _) => 10.height,
                              itemBuilder: (context, index) {
                                final connection = connections[index];
                                final isSelected =
                                    connection.peerUid == _selectedPeerUid;
                                return _ShareConnectionTile(
                                  name: connection.name,
                                  photoUrl: connection.photoUrl,
                                  selected: isSelected,
                                  enabled: !_sharing,
                                  onTap: () => setState(
                                    () => _selectedPeerUid = connection.peerUid,
                                  ),
                                );
                              },
                            ),
                ),
                16.height,
                SizedBox(
                  width: double.infinity,
                  child: Material(
                    color: selected == null || _sharing
                        ? AppColors.primaryMuted.withValues(alpha: 0.45)
                        : AppColors.primaryMuted,
                    borderRadius: BorderRadius.circular(AppStyle.radiusPill),
                    child: InkWell(
                      onTap: selected == null || _sharing
                          ? null
                          : () => _share(selected!),
                      borderRadius:
                          BorderRadius.circular(AppStyle.radiusPill),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 14,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (_sharing)
                              const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Color(0xFF000000),
                                ),
                              )
                            else
                              const Icon(
                                AppIcons.share,
                                size: 16,
                                color: Color(0xFF000000),
                              ),
                            8.width,
                            Flexible(
                              child: ctaLabel.toText(
                                color: const Color(0xFF000000),
                                fontSize: 12,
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
                  ),
                ),
                if (_copiedForName != null) ...[
                  10.height,
                  AppConstant.wait2ShareLinkCopied(_copiedForName!).toText(
                    color: AppColors.primaryMuted,
                    fontSize: 12,
                    fontWeight: AppStyle.w500,
                    textAlign: TextAlign.center,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ShareConnectionTile extends StatelessWidget {
  const _ShareConnectionTile({
    required this.name,
    required this.selected,
    required this.enabled,
    required this.onTap,
    this.photoUrl,
  });

  final String name;
  final String? photoUrl;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hasPhoto = (photoUrl ?? '').trim().isNotEmpty;
    return Material(
      color: AppColors.clear,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(14),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? AppColors.primaryMuted
                  : AppColors.primary.withValues(alpha: 0.28),
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              if (!hasPhoto)
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.primary.withValues(alpha: 0.15),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    AppIcons.person,
                    color: AppColors.primary,
                    size: 22,
                  ),
                )
              else
                ProfileAvatar(photoUrl: photoUrl, name: name, size: 42),
              12.width,
              Expanded(
                child: name.toText(
                  color: AppColors.textPrimary,
                  fontSize: 15,
                  fontWeight: AppStyle.w600,
                  maxLine: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (selected)
                AppConstant.selectedLabel.toText(
                  color: AppColors.primaryMuted,
                  fontSize: 11,
                  fontWeight: AppStyle.w700,
                  letterSpacing: 0.8,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
