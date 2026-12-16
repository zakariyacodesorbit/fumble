import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import 'package:fumble/core/theme/colors.dart';

/// Landscape AI Memory hero — Base44 uses aspect-[16/10] + rounded-3xl gold border.
///
/// Renders nothing until a generated image URL exists. Full Fumble, Half
/// Fumble, and the scan preview share this hero.
class ConnectionAiHeroImage extends StatelessWidget {
  const ConnectionAiHeroImage({
    super.key,
    this.imageUrl,
    this.aspectRatio = 16 / 10,
    this.onTap,
  });

  final String? imageUrl;

  /// Base44 contact detail hero is `aspect-[16/10]`.
  final double aspectRatio;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl?.trim() ?? '';
    if (url.isEmpty) return const SizedBox.shrink();

    final child = CachedNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      alignment: Alignment.center,
      width: double.infinity,
      height: double.infinity,
      placeholder: (_, _) => const ColoredBox(color: AppColors.surface),
      errorWidget: (_, _, _) => const ColoredBox(color: AppColors.surface),
    );

    return Material(
      color: AppColors.clear,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Ink(
          width: double.infinity,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: AppColors.primaryMuted.withValues(alpha: 0.20),
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(23),
            child: AspectRatio(
              aspectRatio: aspectRatio,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
