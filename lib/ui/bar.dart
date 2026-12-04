import 'package:flutter/widgets.dart';
import 'button.dart';
import 'theme/theme.dart';

/// 为各页顶栏统一标题、返回按钮和操作按钮的位置。
class TgBar extends StatelessWidget {
  const TgBar({
    required this.title,
    this.leading,
    this.actions = const [],
    this.leadingInset = 16,
    this.color,
    this.height = Tg.barHeight,
    super.key,
  }) : _transparent = false;

  /// 用于壁纸或玻璃延伸到顶栏后的页面。
  const TgBar.transparent({
    required this.title,
    this.leading,
    this.actions = const [],
    this.leadingInset = 16,
    this.height = Tg.barHeight,
    super.key,
  }) : color = null,
       _transparent = true;

  final Widget title;
  final Widget? leading;
  final List<Widget> actions;
  final Color? color;
  final bool _transparent;
  final double height, leadingInset;

  @override
  Widget build(BuildContext context) {
    final bar = SizedBox(
      height: height,
      child: Row(
        children: [
          leading ?? SizedBox(width: leadingInset),
          Expanded(child: title),
          ...actions,
          if (actions.isNotEmpty) const SizedBox(width: 4),
        ],
      ),
    );
    return _transparent
        ? bar
        : ColoredBox(
            color: color ?? TgTheme.of(context).bar.surface,
            child: bar,
          );
  }
}

class TgBarTitle extends StatelessWidget {
  const TgBarTitle(this.value, {super.key});
  final String value;

  @override
  Widget build(BuildContext context) => Text(
    value,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: Tg.text(
      20,
      color: TgTheme.of(context).bar.title,
      weight: FontWeight.w500,
    ),
  );
}

class TgBarButton extends StatelessWidget {
  const TgBarButton(
    this.icon, {
    required this.label,
    required this.onTap,
    this.width = 48,
    this.height = Tg.barHeight,
    this.iconColor,
    super.key,
  });
  final Color? iconColor;
  final String icon, label;
  final VoidCallback onTap;
  final double width, height;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: TgButton(
      label: label,
      onPressed: onTap,
      padding: EdgeInsets.zero,
      highlightColor: TgTheme.of(context).bar.selector,
      child: Center(
        child: TgIcon(icon, color: iconColor ?? TgTheme.of(context).bar.icon),
      ),
    ),
  );
}
