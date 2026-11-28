import 'package:flutter/widgets.dart';
import 'button.dart';
import 'theme.dart';

/// 为各页顶栏统一标题、返回按钮和操作按钮的位置。
class TgBar extends StatelessWidget {
  const TgBar({
    required this.title,
    this.leading,
    this.actions = const [],
    this.color = Tg.background,
    this.height = Tg.barHeight,
    super.key,
  });
  final Widget title;
  final Widget? leading;
  final List<Widget> actions;
  final Color? color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final bar = SizedBox(
      height: height,
      child: Row(
        children: [
          leading ?? const SizedBox(width: 16),
          Expanded(child: title),
          ...actions,
          if (actions.isNotEmpty) const SizedBox(width: 4),
        ],
      ),
    );
    return color == null ? bar : ColoredBox(color: color!, child: bar);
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
    style: Tg.text(20, weight: FontWeight.w500),
  );
}

class TgBarButton extends StatelessWidget {
  const TgBarButton(
    this.icon, {
    required this.label,
    required this.onTap,
    this.width = 48,
    this.height = Tg.barHeight,
    super.key,
  });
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
      child: Center(child: TgIcon(icon)),
    ),
  );
}
