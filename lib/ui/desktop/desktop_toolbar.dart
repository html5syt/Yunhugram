import 'package:flutter/widgets.dart';

import 'desktop_icon_button.dart';
import '../theme/theme.dart';

/// 桌面顶栏统一底色、最小高度和按钮基线，内容可为标题或搜索框。
class TgDesktopToolbar extends StatelessWidget {
  const TgDesktopToolbar({
    required this.child,
    this.leading,
    this.actions = const [],
    this.startInset = 24,
    super.key,
  });

  static const height = 54.0;
  static const edgeInset = 11.0;

  final Widget child;
  final Widget? leading;
  final List<Widget> actions;
  final double startInset;

  @override
  Widget build(BuildContext context) {
    final header = TgTheme.of(context).desktopHeader;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: header.surface,
        border: Border(bottom: BorderSide(color: header.shadow, width: 1)),
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: startInset, end: edgeInset),
        child: SizedBox(
          height: height,
          child: Row(
            children: [
              if (leading case final button?)
                SizedBox(height: height, child: button),
              Expanded(child: child),
              for (final action in actions)
                SizedBox(height: height, child: action),
            ],
          ),
        ),
      ),
    );
  }
}

/// 24 像素的桌面顶栏图标，复用自绘按钮的悬停和按下反馈。
class TgDesktopToolbarButton extends StatelessWidget {
  const TgDesktopToolbarButton({
    required this.icon,
    required this.label,
    required this.onTap,
    super.key,
  });

  final AssetImage icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = TgTheme.of(context).desktopHeader;
    return SizedBox(
      width: 48,
      child: TgDesktopIconButton(
        label: label,
        onTap: onTap,
        icon: icon,
        iconBounds: const Rect.fromLTWH(10, 15, 24, 24),
        pressBounds: const Rect.fromLTWH(1, 6, 42, 42),
        color: colors.back,
        hoverColor: colors.backHover,
        pressColor: colors.backPressed,
      ),
    );
  }
}
