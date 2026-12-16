import 'package:flutter/material.dart';

import 'package:fumble/core/theme/colors.dart';
import 'package:fumble/utils/style.dart';
import 'package:fumble/view/widgets/extention/int_extension.dart';
import 'package:fumble/view/widgets/extention/string_extension.dart';
import 'package:fumble/view/widgets/navigation/back_icon_button.dart';

class AppAppBar extends StatelessWidget implements PreferredSizeWidget {
  const AppAppBar({
    super.key,
    this.title,
    this.leading,
    this.actions,
    this.showBack = false,
    this.onBack,
    this.brandTitle = false,
    this.centerTitle = true,
    this.headingBelowActions = false,
    this.titleFontSize = 20,
    this.titleFontWeight = AppStyle.w600,
  });

  final String? title;
  final Widget? leading;
  final List<Widget>? actions;
  final bool showBack;
  final VoidCallback? onBack;
  final bool brandTitle;
  final bool centerTitle;

  /// Back button and heading sit on a row under the action icons.
  final bool headingBelowActions;
  final double titleFontSize;
  final FontWeight titleFontWeight;

  static const _headingBand = 48.0;

  bool get _headingBelow => headingBelowActions && !brandTitle;

  double get _toolbarHeight {
    if (_headingBelow) return 52;
    return kToolbarHeight;
  }

  double get _bottomBand => _headingBelow ? _headingBand : 0;

  @override
  Size get preferredSize => Size.fromHeight(_toolbarHeight + _bottomBand);

  Widget? _label() {
    final value = title;
    if (value == null) return null;
    if (!brandTitle) {
      return value.toText(
        color: AppColors.textPrimary,
        fontSize: titleFontSize,
        fontWeight: titleFontWeight,
      );
    }
    final size = 26.h;
    final style = TextStyle(
      color: AppColors.primary,
      fontSize: size,
      height: 1,
      fontFamily: AppStyle.fontFamily,
      fontFamilyFallback: AppStyle.fontFamilyFallback,
      fontWeight: FontWeight.w900,
      letterSpacing: 1,
    );
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.45
      ..color = AppColors.primary;
    return Stack(
      alignment: Alignment.center,
      children: [
        Text(value, style: style),
        Text(value, style: style.copyWith(foreground: stroke)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final label = _label();
    final back = leading ?? (showBack ? BackIconButton(onTap: onBack) : null);
    final headingBelow = _headingBelow;
    return AppBar(
      toolbarHeight: _toolbarHeight,
      centerTitle: centerTitle,
      leading: headingBelow ? null : back,
      automaticallyImplyLeading: !headingBelow && (leading != null || showBack),
      title: brandTitle ? label : (headingBelow ? null : label),
      actions: actions,
      bottom: headingBelow
          ? PreferredSize(
              preferredSize: const Size.fromHeight(_headingBand),
              child: SizedBox(
                height: _headingBand,
                child: Row(
                  children: [
                    ?back,
                    if (label != null)
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: label,
                        ),
                      ),
                  ],
                ),
              ),
            )
          : null,
    );
  }
}
