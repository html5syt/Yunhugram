import 'package:flutter/widgets.dart';

import '../../../ui/button.dart';
import '../../../ui/theme/theme.dart';

/// 复刻 Telegram `ChatActivity.pagedownButton`：向上浏览历史时在右下角显示回到底部圆钮。
class ChatPageDownButton extends StatelessWidget {
  const ChatPageDownButton({
    required this.visible,
    required this.label,
    required this.desktop,
    required this.onPressed,
    super.key,
  });

  final bool visible;
  final String label;
  final bool desktop;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    final fill = desktop
        ? palette.desktopComposer.surface
        : palette.chat.composer.glass.solid.withValues(alpha: 0.92);
    final iconColor = desktop
        ? palette.desktopComposer.hint
        : palette.chat.composer.hint;
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: duration,
        curve: Curves.easeOutCubic,
        child: AnimatedScale(
          scale: visible ? 1 : 0.72,
          duration: duration,
          curve: Curves.easeOutCubic,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: fill,
              shape: BoxShape.circle,
              border: Border.all(color: palette.divider, width: 0.5),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x24000000),
                  blurRadius: 6,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: SizedBox.square(
              dimension: 42,
              child: TgButton(
                label: label,
                radius: 21,
                padding: EdgeInsets.zero,
                onPressed: onPressed,
                child: Center(
                  child: CustomPaint(
                    size: const Size.square(18),
                    painter: _DownChevronPainter(iconColor),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DownChevronPainter extends CustomPainter {
  const _DownChevronPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path()
      ..moveTo(size.width * 0.22, size.height * 0.36)
      ..lineTo(size.width * 0.50, size.height * 0.66)
      ..lineTo(size.width * 0.78, size.height * 0.36);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_DownChevronPainter old) => old.color != color;
}
