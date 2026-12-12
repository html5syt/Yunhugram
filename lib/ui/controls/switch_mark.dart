import 'package:flutter/widgets.dart';

import '../motion.dart';
import '../theme/theme.dart';

/// 复刻 Telegram 桌面与移动统一的圆角开关，轨道颜色与滑块位置按 EASE_OUT_QUINT 平滑过渡。
class TgSwitchMark extends StatelessWidget {
  const TgSwitchMark({required this.checked, super.key});

  final bool checked;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final track = checked
        ? palette.accentText
        : palette.secondaryText.withValues(alpha: 0.35);
    final duration = TgMotion.of(context, TgMotion.control);
    return AnimatedContainer(
      duration: duration,
      curve: TgMotion.easeOutQuint,
      width: 38,
      height: 20,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: track,
        borderRadius: BorderRadius.circular(10),
      ),
      child: AnimatedAlign(
        duration: duration,
        curve: TgMotion.easeOutQuint,
        alignment: checked ? Alignment.centerRight : Alignment.centerLeft,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xffffffff),
            shape: BoxShape.circle,
            boxShadow: const [
              BoxShadow(
                color: Color(0x28000000),
                blurRadius: 2,
                offset: Offset(0, 1),
              ),
            ],
          ),
          child: const SizedBox.square(dimension: 16),
        ),
      ),
    );
  }
}
