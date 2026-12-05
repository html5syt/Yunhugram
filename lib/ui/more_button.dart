import 'package:flutter/widgets.dart';

import 'bar.dart';
import 'desktop/desktop_icon_button.dart';
import 'platform.dart';
import 'theme/theme.dart';

/// 顶栏更多按钮；桌面版使用原件和独立的按下圆形范围。
class TgMoreButton extends StatelessWidget {
  const TgMoreButton({
    required this.label,
    required this.onTap,
    this.iconColor,
    super.key,
  });

  final String label;
  final VoidCallback onTap;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    if (!tgIsDesktopLayout(context)) {
      return TgBarButton(
        'ic_ab_other',
        label: label,
        onTap: onTap,
        iconColor: iconColor,
      );
    }
    final palette = TgTheme.of(context);
    return SizedBox(
      width: 48,
      child: TgDesktopIconButton(
        label: label,
        onTap: onTap,
        icon: const AssetImage('assets/telegram/title_menu_dots.png'),
        iconBounds: const Rect.fromLTWH(18, 17, 8, 20),
        pressBounds: const Rect.fromLTWH(1, 6, 42, 42),
        color: palette.brightness == Brightness.dark
            ? const Color(0xff737e87)
            : palette.desktopMenu.icon,
        hoverColor: palette.desktopMenu.hotIcon,
        pressColor: palette.desktopMenu.hover,
      ),
    );
  }
}
