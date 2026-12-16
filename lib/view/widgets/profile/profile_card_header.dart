import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:shimmer/shimmer.dart';

import 'package:fumble/core/theme/colors.dart';
import 'package:fumble/utils/app_assets.dart';
import 'package:fumble/utils/constant.dart';
import 'package:fumble/utils/style.dart';
import 'package:fumble/view/widgets/buttons/pill_button.dart';
import 'package:fumble/view/widgets/extention/int_extension.dart';
import 'package:fumble/view/widgets/extention/string_extension.dart';
import 'package:fumble/view/widgets/extention/widget_extension.dart';
import 'package:fumble/view/widgets/inputs/custom_text_field.dart';
import 'package:fumble/view/widgets/inputs/phone_country_field.dart';
import 'package:fumble/view/widgets/layout/profile_avatar.dart';

/// Shared profile header for My Fumble, Fumble Preview, and Connection Detail.
///
/// Toggle visibility / editability per field so each screen can customize
/// without forking the layout.
class ProfileCardHeader extends StatelessWidget {
  const ProfileCardHeader({
    super.key,
    required this.name,
    this.eyebrow,
    this.photoUrl,
    this.localFile,
    this.avatarAsset,
    this.avatarSize = 120,
    this.onPhotoTap,
    this.avatarLoading = false,
    // Name
    this.showNameEditIcon = false,
    this.editingName = false,
    this.nameController,
    this.onNameTap,
    this.onNameChanged,
    this.onNameTapOutside,
    // Bio
    this.bio,
    this.showBio = true,
    this.hideBioWhenEmpty = false,
    this.bioPlaceholder = AppConstant.addBio,
    this.editingBio = false,
    this.bioController,
    this.onBioTap,
    this.onBioChanged,
    this.onBioTapOutside,
    // Contact
    this.phone,
    this.email,
    this.showContact = true,
    this.contactLoading = false,
    this.emptyPhoneLabel = AppConstant.addPhone,
    this.emptyEmailLabel = 'No email',
    this.editingPhone = false,
    this.phoneController,
    this.phoneFieldKey,
    this.phoneDialCode,
    this.phoneCountryCode,
    this.onPhoneTap,
    this.onPhoneChanged,
    this.onPhoneCountryChanged,
    this.onPhoneTapOutside,
    // Actions
    this.showActions = true,
    this.showEmail = true,
    this.showWhatsAppIcon = false,
    this.showInlineWhatsAppIcon,
    this.onCall,
    this.onText,
    this.onWhatsApp,
    this.topSpacing = 20,
    this.eyebrowFontSize = 14,
    this.eyebrowLetterSpacing = 1.2,
    this.nameFontSize,
    this.nameFontWeight = AppStyle.w700,
  });

  final String name;
  final String? eyebrow;
  final double eyebrowFontSize;
  final double eyebrowLetterSpacing;
  final double? nameFontSize;
  final FontWeight nameFontWeight;
  final String? photoUrl;
  final File? localFile;
  final String? avatarAsset;
  final double avatarSize;
  final VoidCallback? onPhotoTap;
  final bool avatarLoading;

  final bool showNameEditIcon;
  final bool editingName;
  final TextEditingController? nameController;
  final VoidCallback? onNameTap;
  final ValueChanged<String>? onNameChanged;
  final VoidCallback? onNameTapOutside;

  final String? bio;
  final bool showBio;
  final bool hideBioWhenEmpty;
  final String bioPlaceholder;
  final bool editingBio;
  final TextEditingController? bioController;
  final VoidCallback? onBioTap;
  final ValueChanged<String>? onBioChanged;
  final VoidCallback? onBioTapOutside;

  final String? phone;
  final String? email;
  final bool showContact;
  final bool contactLoading;
  final String emptyPhoneLabel;
  final String emptyEmailLabel;
  final bool editingPhone;
  final TextEditingController? phoneController;
  final GlobalKey<PhoneCountryFieldState>? phoneFieldKey;
  final String? phoneDialCode;
  final String? phoneCountryCode;
  final VoidCallback? onPhoneTap;
  final ValueChanged<String>? onPhoneChanged;
  final VoidCallback? onPhoneCountryChanged;
  final VoidCallback? onPhoneTapOutside;

  final bool showActions;
  final bool showEmail;

  /// Small WhatsApp badge beside name / phone. Defaults to [showWhatsAppIcon].
  /// Pass false to keep the WhatsApp action button without the inline glyphs.
  final bool showWhatsAppIcon;
  final bool? showInlineWhatsAppIcon;
  final VoidCallback? onCall;
  final VoidCallback? onText;
  final VoidCallback? onWhatsApp;
  final double topSpacing;

  @override
  Widget build(BuildContext context) {
    final bioText = bio?.trim() ?? '';
    final showBioRow =
        showBio && (editingBio || !hideBioWhenEmpty || bioText.isNotEmpty);
    final inlineWhatsApp = showInlineWhatsAppIcon ?? showWhatsAppIcon;

    return SizedBox(
      width: double.infinity,
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(height: topSpacing),
        if (eyebrow != null && eyebrow!.trim().isNotEmpty) ...[
          SizedBox(
            width: double.infinity,
            child: eyebrow!.toText(
              color: AppColors.primary,
              fontSize: eyebrowFontSize,
              fontWeight: AppStyle.w600,
              letterSpacing: eyebrowLetterSpacing,
              textAlign: TextAlign.center,
            ),
          ),
          12.height,
        ],
        if (avatarLoading)
          _ShimmerBox(
            width: avatarSize,
            height: avatarSize,
            radius: avatarSize / 2,
          )
        else
          ProfileAvatar(
            photoUrl: photoUrl,
            localFile: localFile,
            avatarAsset: avatarAsset,
            name: name,
            size: avatarSize,
            onTap: onPhotoTap,
          ),
        16.height,
        _NameRow(
          name: name,
          showEditIcon: showNameEditIcon,
          showWhatsAppIcon: inlineWhatsApp,
          editing: editingName,
          controller: nameController,
          onTap: onNameTap,
          onChanged: onNameChanged,
          onTapOutside: onNameTapOutside,
          onWhatsApp: onWhatsApp,
          fontSize: nameFontSize,
          fontWeight: nameFontWeight,
        ),
        if (contactLoading) ...[
          10.height,
          const _ShimmerBox(width: 180, height: 14, radius: 8),
          18.height,
          const _ShimmerBox(width: 140, height: 16, radius: 8),
          10.height,
          const _ShimmerBox(width: 200, height: 16, radius: 8),
          20.height,
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: const [
              _ShimmerBox(width: 85, height: 38, radius: 99),
              SizedBox(width: 12),
              _ShimmerBox(width: 85, height: 38, radius: 99),
            ],
          ),
        ] else ...[
          if (showBioRow) ...[
            2.height,
            _BioRow(
              bioText: bioText,
              placeholder: bioPlaceholder,
              editing: editingBio,
              controller: bioController,
              onTap: onBioTap,
              onChanged: onBioChanged,
              onTapOutside: onBioTapOutside,
            ),
          ],
          if (showContact) ...[
            16.height,
            if (editingPhone &&
                phoneController != null &&
                phoneFieldKey != null)
              TapRegion(
                onTapOutside: (_) {
                  FocusManager.instance.primaryFocus?.unfocus();
                  onPhoneTapOutside?.call();
                },
                child: PhoneCountryField(
                  key: phoneFieldKey,
                  controller: phoneController!,
                  initialDialCode: phoneDialCode,
                  initialCountryCode: phoneCountryCode,
                  textInputAction: TextInputAction.done,
                  onChanged: onPhoneChanged,
                  onCountryChanged: onPhoneCountryChanged,
                  onSubmitted: (_) {
                    FocusManager.instance.primaryFocus?.unfocus();
                    onPhoneTapOutside?.call();
                  },
                ),
              )
            else
              _ContactLine(
                value: phone,
                emptyLabel: emptyPhoneLabel,
                onTap: onPhoneTap,
                showWhatsAppIcon: inlineWhatsApp,
                onWhatsApp: onWhatsApp,
              ),
            if (showEmail) ...[
              10.height,
              _ContactLine(
                value: email,
                emptyLabel: emptyEmailLabel,
                onTap: null,
              ),
            ],
          ],
          if (showActions) ...[
            20.height,
            Row(
              children: [
                Expanded(
                  child: PillButton(
                    label: AppConstant.call,
                    icon: AppIcons.phone,
                    foregroundColor: AppColors.primary,
                    borderColor: AppColors.primaryMuted,
                    onTap: onCall,
                  ),
                ),
                8.width,
                Expanded(
                  child: PillButton(
                    label: AppConstant.text,
                    icon: AppIcons.chat,
                    backgroundColor: AppColors.surfaceElevated,
                    foregroundColor: AppColors.textPrimary,
                    borderColor: AppColors.textDisabled,
                    onTap: onText,
                  ),
                ),
                if (showWhatsAppIcon) ...[
                  8.width,
                  Expanded(
                    child: PillButton(
                      label: AppConstant.whatsApp,
                      iconAsset: AppIcons.iconWhatsapp,
                      // Base44: border-emerald-500/60 bg-emerald-500/10 text-emerald-400
                      backgroundColor:
                          AppColors.whatsApp.withValues(alpha: 0.10),
                      foregroundColor: const Color(0xFF34D399),
                      borderColor: AppColors.whatsApp.withValues(alpha: 0.60),
                      onTap: onWhatsApp,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ],
      ),
    );
  }
}

class _NameRow extends StatelessWidget {
  const _NameRow({
    required this.name,
    required this.showEditIcon,
    required this.editing,
    this.showWhatsAppIcon = false,
    this.controller,
    this.onTap,
    this.onChanged,
    this.onTapOutside,
    this.onWhatsApp,
    this.fontSize,
    this.fontWeight = AppStyle.w700,
  });

  final String name;
  final bool showEditIcon;
  final bool showWhatsAppIcon;
  final bool editing;
  final TextEditingController? controller;
  final VoidCallback? onTap;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onTapOutside;
  final VoidCallback? onWhatsApp;
  final double? fontSize;
  final FontWeight fontWeight;

  @override
  Widget build(BuildContext context) {
    if (editing && controller != null) {
      return CustomTextField(
        controller: controller!,
        hintText: name,
        onChanged: onChanged,
        onTapOutside: onTapOutside,
        autofocus: true,
      );
    }

    final gapEdit = 6.w;
    final gapWhatsApp = 8.w;
    const editSize = 18.0;
    // Base44 name row: h-5 (20)
    const whatsAppSize = 20.0;
    var reserved = 0.0;
    List<Widget> trailing() {
      return [
        if (showEditIcon) ...[
          SizedBox(width: gapEdit),
          _editIcon(onTap),
        ],
        if (showWhatsAppIcon && onWhatsApp != null) ...[
          SizedBox(width: gapWhatsApp),
          _whatsAppIcon(size: whatsAppSize, onTap: onWhatsApp),
        ],
      ];
    }

    if (showEditIcon) reserved += gapEdit + editSize;
    if (showWhatsAppIcon && onWhatsApp != null) {
      reserved += gapWhatsApp + whatsAppSize;
    }

    return _CenteredCluster(
      text: name,
      maxLines: 2,
      trailingWidth: reserved,
      trailing: trailing,
      onTap: onTap,
      style: TextStyle(
        color: AppColors.textPrimary,
        fontSize: fontSize ?? 28.h,
        fontFamily: AppStyle.fontFamily,
        fontFamilyFallback: AppStyle.fontFamilyFallback,
        fontWeight: fontWeight,
      ),
    );
  }
}

Widget _editIcon(VoidCallback? onTap) {
  final icon = SvgPicture.asset(
    AppIcons.iconEdit,
    width: 18,
    height: 18,
    colorFilter: const ColorFilter.mode(
      AppColors.textTertiary,
      BlendMode.srcIn,
    ),
  );
  if (onTap == null) return icon;
  return icon.onPress(onTap);
}

Widget _whatsAppIcon({required double size, VoidCallback? onTap}) {
  // Base44: filled WhatsApp glyph in emerald-400, opens wa.me when shared.
  final icon = ColorFiltered(
    colorFilter: const ColorFilter.mode(Color(0xFF34D399), BlendMode.srcIn),
    child: Image.asset(
      AppIcons.iconWhatsapp,
      width: size,
      height: size,
    ),
  );
  if (onTap == null) return icon;
  return Semantics(
    button: true,
    label: AppConstant.whatsApp,
    child: icon.onPress(onTap),
  );
}

class _BioRow extends StatelessWidget {
  const _BioRow({
    required this.bioText,
    required this.placeholder,
    required this.editing,
    this.controller,
    this.onTap,
    this.onChanged,
    this.onTapOutside,
  });

  final String bioText;
  final String placeholder;
  final bool editing;
  final TextEditingController? controller;
  final VoidCallback? onTap;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onTapOutside;

  @override
  Widget build(BuildContext context) {
    if (editing && controller != null) {
      return CustomTextField(
        controller: controller!,
        hintText: AppConstant.bioHint,
        maxLine: 3,
        onChanged: onChanged,
        onTapOutside: onTapOutside,
        autofocus: true,
      );
    }

    final text = Text(
      bioText.isNotEmpty ? bioText : placeholder,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: TextStyle(
        color: bioText.isNotEmpty
            ? AppColors.textTertiary
            : AppColors.textDisabled,
        fontSize: 14.h,
        fontFamily: AppStyle.fontFamily,
        fontFamilyFallback: AppStyle.fontFamilyFallback,
        fontWeight: AppStyle.w500,
      ),
    );
    return SizedBox(
      width: double.infinity,
      child: onTap == null ? text : text.onPress(onTap!),
    );
  }
}

class _ContactLine extends StatelessWidget {
  const _ContactLine({
    required this.value,
    required this.emptyLabel,
    this.onTap,
    this.showWhatsAppIcon = false,
    this.onWhatsApp,
  });

  final String? value;
  final String emptyLabel;
  final VoidCallback? onTap;
  final bool showWhatsAppIcon;
  final VoidCallback? onWhatsApp;

  @override
  Widget build(BuildContext context) {
    // Always normalize through the single app-wide phone format.
    final formatted = PhoneCountryField.formatDisplay(value);
    final hasValue = formatted.isNotEmpty;
    final display = hasValue ? formatted : emptyLabel;

    // Base44: WA glyph beside phone when WhatsApp is shared (h-4).
    final showIcon = showWhatsAppIcon && onWhatsApp != null;
    final gap = 8.w;
    const iconSize = 16.0;
    return _CenteredCluster(
      text: display,
      onTap: onTap,
      trailingWidth: showIcon ? gap + iconSize : 0,
      trailing: showIcon
          ? () => [
              SizedBox(width: gap),
              _whatsAppIcon(size: iconSize, onTap: onWhatsApp),
            ]
          : null,
      style: TextStyle(
        // Base44: text-base font-semibold tabular-nums tracking-tight text-white
        color: hasValue ? AppColors.textPrimary : AppColors.textDisabled,
        fontSize: 16,
        fontFamily: AppStyle.fontFamily,
        fontFamilyFallback: AppStyle.fontFamilyFallback,
        fontWeight: hasValue ? AppStyle.w600 : AppStyle.w500,
        letterSpacing: hasValue ? -0.4 : 0,
        fontFeatures: hasValue
            ? const [FontFeature.tabularFigures()]
            : null,
      ),
    );
  }
}

/// Full-width centered text. Trailing icons sit just after the words.
class _CenteredCluster extends StatelessWidget {
  const _CenteredCluster({
    required this.text,
    required this.style,
    this.trailing,
    this.trailingWidth = 0,
    this.maxLines = 1,
    this.onTap,
  });

  final String text;
  final TextStyle style;
  final List<Widget> Function()? trailing;
  final double trailingWidth;
  final int maxLines;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          maxLines: maxLines,
          textDirection: Directionality.of(context),
          ellipsis: '…',
        )..layout(maxWidth: maxWidth);
        final textWidth = painter.width;
        painter.dispose();

        Widget label = SizedBox(
          width: maxWidth,
          child: Text(
            text,
            style: style,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        );
        if (onTap != null) label = label.onPress(onTap!);

        final buildTrailing = trailing;
        if (buildTrailing == null || trailingWidth <= 0) return label;

        final shift = textWidth / 2 + trailingWidth / 2;
        final maxShift = ((maxWidth - trailingWidth) / 2).clamp(0.0, maxWidth);
        return SizedBox(
          width: maxWidth,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              label,
              Transform.translate(
                offset: Offset(shift > maxShift ? maxShift : shift, 0),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: buildTrailing(),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ShimmerBox extends StatelessWidget {
  const _ShimmerBox({
    required this.width,
    required this.height,
    required this.radius,
  });

  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: AppColors.surfaceElevated,
      highlightColor: AppColors.textDisabled.withValues(alpha: 0.35),
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
    );
  }
}
