import 'package:flutter/widgets.dart';

import '../../../ui/button.dart';
import '../../../ui/painting/desktop_text.dart';
import '../../../ui/motion.dart';
import '../../../ui/theme/theme.dart';

/// 复刻 Telegram `ChatActivity.pagedownButton`：向上浏览历史时在右下角显示回到底部圆钮与未读角标。
class ChatPageDownButton extends StatelessWidget {
  const ChatPageDownButton({
    required this.visible,
    required this.label,
    required this.desktop,
    required this.onPressed,
    this.unreadCount = 0,
    super.key,
  });

  final bool visible;
  final String label;
  final bool desktop;
  final int unreadCount;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : TgMotion.control;
    final dark = palette.brightness == Brightness.dark;
    final fill = desktop
        ? (dark ? const Color(0xff1d2b3a) : const Color(0xffffffff))
        : palette.chat.composer.glass.solid.withValues(alpha: 0.92);
    final iconColor = desktop
        ? (dark ? const Color(0xffadb4ba) : const Color(0xff808384))
        : palette.chat.composer.hint;
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: duration,
        curve: TgMotion.easeOutQuint,
        child: AnimatedScale(
          scale: visible ? 1 : 0.72,
          duration: duration,
          curve: TgMotion.easeOutQuint,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              DecoratedBox(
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
              if (unreadCount > 0)
                Positioned(
                  top: -12,
                  child: IgnorePointer(
                    child: Container(
                      constraints: const BoxConstraints(
                        minWidth: 22,
                        minHeight: 20,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: palette.accentText,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '$unreadCount',
                        style: desktop
                            ? tgDesktopText(
                                11,
                                const Color(0xffffffff),
                                semibold: true,
                              )
                            : Tg.text(
                                11,
                                color: const Color(0xffffffff),
                                weight: FontWeight.w600,
                              ),
                      ),
                    ),
                  ),
                ),
            ],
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
