import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import 'package:fumble/core/theme/colors.dart';
import 'package:fumble/utils/constant.dart';
import 'package:fumble/utils/style.dart';
import 'package:fumble/view/widgets/dialogs/app_bottom_sheet.dart';
import 'package:fumble/view/widgets/dialogs/download_progress_dialog.dart';
import 'package:fumble/view/widgets/extention/int_extension.dart';
import 'package:fumble/view/widgets/extention/string_extension.dart';
import 'package:fumble/view/widgets/feedback/custom_snackbar.dart';

/// Download / playback speed / in-app PiP for [VideoPlayerController].
abstract final class VideoPlayerActions {
  VideoPlayerActions._();

  static const speeds = <double>[0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  static OverlayEntry? _pipEntry;
  static VideoPlayerController? _pipController;

  static Future<void> showOptions({
    required BuildContext context,
    required VideoPlayerController? controller,
    required String videoUrl,
  }) {
    final url = videoUrl.trim();
    final ready = controller != null && controller.value.isInitialized;

    return showAppBottomSheet<void>(
      context: context,
      title: AppConstant.wait2VideoOptions,
      builder: (sheetContext) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _OptionRow(
              icon: Icons.download_rounded,
              label: AppConstant.wait2Download,
              onTap: () async {
                await Navigator.of(sheetContext).maybePop();
                if (!context.mounted) return;
                await download(url: url);
              },
            ),
            _OptionRow(
              icon: Icons.slow_motion_video_rounded,
              label: AppConstant.wait2PlaybackSpeed,
              enabled: ready,
              onTap: () async {
                await Navigator.of(sheetContext).maybePop();
                if (!context.mounted || !ready) return;
                await showPlaybackSpeedSheet(
                  context: context,
                  controller: controller,
                );
              },
            ),
            _OptionRow(
              icon: Icons.picture_in_picture_alt_rounded,
              label: AppConstant.wait2PictureInPicture,
              enabled: url.isNotEmpty,
              onTap: () async {
                await Navigator.of(sheetContext).maybePop();
                if (!context.mounted) return;
                await enterPictureInPicture(
                  context: context,
                  source: controller,
                  videoUrl: url,
                );
              },
            ),
          ],
        );
      },
    );
  }

  /// Downloads the clip, then opens the system share sheet.
  static Future<void> share({
    required BuildContext context,
    required String url,
    required String title,
  }) {
    final name = title.trim().isEmpty ? 'a video' : title.trim();
    return _saveThenShare(
      url: url,
      text: 'I made $name on Fumble.',
      subject: name,
      sharePositionOrigin: _shareOrigin(context),
    );
  }

  static Rect? _shareOrigin(BuildContext context) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  static Future<void> download({required String url}) {
    return _saveThenShare(
      url: url,
      text: AppConstant.wait2DownloadShareText,
    );
  }

  static Future<void> _saveThenShare({
    required String url,
    required String text,
    String? subject,
    Rect? sharePositionOrigin,
  }) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      showAppToast(AppConstant.wait2DownloadFailed, isError: true);
      return;
    }

    final progress = await showDownloadProgressDialog(
      message: AppConstant.wait2Downloading,
    );
    HttpClient? client;
    try {
      final uri = Uri.parse(trimmed);
      client = HttpClient();
      final request = await client.getUrl(uri);
      final response = await request.close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StateError('HTTP ${response.statusCode}');
      }

      final contentLength = response.contentLength;
      final hasTotal = contentLength > 0;
      progress.value = DownloadProgress(
        received: 0,
        total: hasTotal ? contentLength : null,
        indeterminate: !hasTotal,
      );

      final file = File(
        '${Directory.systemTemp.path}/fumble_video_'
        '${DateTime.now().millisecondsSinceEpoch}.mp4',
      );
      final sink = file.openWrite();
      var received = 0;
      var lastReportedPercent = -1;
      var lastReportedAt = DateTime.fromMillisecondsSinceEpoch(0);
      await for (final chunk in response) {
        sink.add(chunk);
        received += chunk.length;
        final next = DownloadProgress(
          received: received,
          total: hasTotal ? contentLength : null,
          indeterminate: !hasTotal,
        );
        final now = DateTime.now();
        final percentChanged = next.percent != lastReportedPercent;
        final timedOut =
            now.difference(lastReportedAt) >= const Duration(milliseconds: 50);
        if (percentChanged || timedOut) {
          lastReportedPercent = next.percent;
          lastReportedAt = now;
          progress.value = next;
        }
      }
      await sink.flush();
      await sink.close();
      client.close(force: true);
      client = null;

      // Snap to 100% briefly so the ring completes before dismiss.
      if (hasTotal) {
        progress.value = DownloadProgress(
          received: contentLength,
          total: contentLength,
          indeterminate: false,
        );
        await Future<void>.delayed(const Duration(milliseconds: 220));
      }

      hideDownloadProgressDialog();
      await Future<void>.delayed(const Duration(milliseconds: 16));
      progress.dispose();

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'video/mp4')],
          text: text,
          subject: subject,
          sharePositionOrigin: sharePositionOrigin,
        ),
      );
    } catch (e) {
      debugPrint('[VideoPlayerActions] download failed: $e');
      hideDownloadProgressDialog();
      await Future<void>.delayed(const Duration(milliseconds: 16));
      progress.dispose();
      showAppToast(AppConstant.wait2DownloadFailed, isError: true);
    } finally {
      client?.close(force: true);
    }
  }

  static Future<void> showPlaybackSpeedSheet({
    required BuildContext context,
    required VideoPlayerController controller,
  }) {
    final current = controller.value.playbackSpeed;
    return showAppBottomSheet<void>(
      context: context,
      title: AppConstant.wait2PlaybackSpeed,
      builder: (sheetContext) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final speed in speeds)
              _OptionRow(
                icon: speed == current
                    ? Icons.radio_button_checked
                    : Icons.radio_button_off,
                label: speed == 1.0
                    ? AppConstant.wait2SpeedNormal
                    : '${speed}x',
                onTap: () async {
                  await controller.setPlaybackSpeed(speed);
                  if (sheetContext.mounted) {
                    await Navigator.of(sheetContext).maybePop();
                  }
                  showAppToast(
                    AppConstant.wait2SpeedSet(
                      speed == 1.0 ? AppConstant.wait2SpeedNormal : '${speed}x',
                    ),
                  );
                },
              ),
          ],
        );
      },
    );
  }

  /// In-app floating PiP window (cross-platform).
  static Future<void> enterPictureInPicture({
    required BuildContext context,
    required String videoUrl,
    VideoPlayerController? source,
  }) async {
    final url = videoUrl.trim();
    if (url.isEmpty) {
      showAppToast(AppConstant.wait2PipFailed, isError: true);
      return;
    }

    await closePictureInPicture();
    if (!context.mounted) return;

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) {
      showAppToast(AppConstant.wait2PipFailed, isError: true);
      return;
    }

    final pipController = VideoPlayerController.networkUrl(Uri.parse(url));
    _pipController = pipController;

    try {
      await pipController.initialize();
      final speed = source?.value.playbackSpeed ?? 1.0;
      final position = source?.value.position ?? Duration.zero;
      await pipController.setPlaybackSpeed(speed);
      await pipController.seekTo(position);
      await pipController.setLooping(true);
      await pipController.play();
      await source?.pause();
    } catch (e) {
      debugPrint('[VideoPlayerActions] pip init failed: $e');
      await pipController.dispose();
      _pipController = null;
      showAppToast(AppConstant.wait2PipFailed, isError: true);
      return;
    }

    if (!context.mounted) {
      await pipController.dispose();
      _pipController = null;
      return;
    }

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) => _PipOverlay(
        controller: pipController,
        onClose: closePictureInPicture,
      ),
    );
    _pipEntry = entry;
    overlay.insert(entry);
    showAppToast(AppConstant.wait2PipStarted);
  }

  static Future<void> closePictureInPicture() async {
    _pipEntry?.remove();
    _pipEntry = null;
    final controller = _pipController;
    _pipController = null;
    if (controller == null) return;
    try {
      await controller.pause();
    } catch (_) {}
    await controller.dispose();
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.enabled = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final color = enabled
        ? AppColors.textPrimary
        : AppColors.textPrimary.withValues(alpha: 0.35);
    return Material(
      color: AppColors.clear,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
          child: Row(
            children: [
              Icon(icon, color: color, size: 22),
              14.width,
              Expanded(
                child: label.toText(
                  color: color,
                  fontSize: 15,
                  fontWeight: AppStyle.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PipOverlay extends StatefulWidget {
  const _PipOverlay({
    required this.controller,
    required this.onClose,
  });

  final VideoPlayerController controller;
  final Future<void> Function() onClose;

  @override
  State<_PipOverlay> createState() => _PipOverlayState();
}

class _PipOverlayState extends State<_PipOverlay> {
  static const _width = 160.0;
  static const _height = 284.0;

  late Offset _offset;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTick);
    _offset = Offset.zero;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_offset == Offset.zero) {
      final size = MediaQuery.sizeOf(context);
      final padding = MediaQuery.paddingOf(context);
      _offset = Offset(
        size.width - _width - 16,
        size.height - _height - padding.bottom - 96,
      );
    }
  }

  void _onTick() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTick);
    super.dispose();
  }

  void _togglePlay() {
    final c = widget.controller;
    if (!c.value.isInitialized) return;
    if (c.value.isPlaying) {
      c.pause();
    } else {
      c.play();
    }
  }

  @override
  Widget build(BuildContext context) {
    final playing = widget.controller.value.isPlaying;
    return Positioned(
      left: _offset.dx,
      top: _offset.dy,
      child: GestureDetector(
        onPanUpdate: (details) {
          setState(() => _offset += details.delta);
        },
        child: Material(
          elevation: 10,
          color: AppColors.background,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: _width,
            height: _height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (widget.controller.value.isInitialized)
                  FittedBox(
                    fit: BoxFit.contain,
                    child: SizedBox(
                      width: widget.controller.value.size.width,
                      height: widget.controller.value.size.height,
                      child: VideoPlayer(widget.controller),
                    ),
                  )
                else
                  const ColoredBox(color: AppColors.background),
                Positioned(
                  top: 6,
                  right: 6,
                  child: InkWell(
                    onTap: () => widget.onClose(),
                    customBorder: const CircleBorder(),
                    child: Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.background.withValues(alpha: 0.72),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.close_rounded,
                        color: AppColors.textPrimary,
                        size: 16,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    color: AppColors.background.withValues(alpha: 0.55),
                    child: Row(
                      children: [
                        InkWell(
                          onTap: _togglePlay,
                          child: Icon(
                            playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            color: AppColors.textPrimary,
                            size: 22,
                          ),
                        ),
                        const Spacer(),
                        AppConstant.wait2PictureInPicture.toText(
                          color: AppColors.textPrimary,
                          fontSize: 10,
                          fontWeight: AppStyle.w600,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
