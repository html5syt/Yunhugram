import 'package:flutter/widgets.dart';

import 'button.dart';
import 'glass_surface.dart';

/// 顶栏的圆形单键和多键胶囊，尺寸取自 `SimpleActionBar`。
class TgGlassActions extends StatelessWidget {
  const TgGlassActions({required this.actions, super.key});

  static const height = 46.0;
  static const outerInset = 6.0;
  static const _slot = 38.0, _innerInset = 4.0;

  final List<Widget> actions;

  static double widthFor(int count) => count * _slot + 2 * _innerInset;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widthFor(actions.length),
    height: height,
    child: TgGlassSurface(
      radius: height / 2,
      solid:
          MediaQuery.disableAnimationsOf(context) ||
          MediaQuery.accessibleNavigationOf(context),
      child: Row(
        children: [
          const SizedBox(width: _innerInset),
          for (final action in actions) SizedBox(width: _slot, child: action),
          const SizedBox(width: _innerInset),
        ],
      ),
    ),
  );
}

/// 胶囊内的图标按钮，保留键盘操作与辅助朗读。
class TgGlassAction extends StatelessWidget {
  const TgGlassAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    super.key,
  });

  final Widget icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TgButton(
    label: label,
    onPressed: onPressed,
    padding: EdgeInsets.zero,
    child: Center(child: icon),
  );
}
