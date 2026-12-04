import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../ui/controls/row_interaction.dart';
import '../../../ui/button.dart';
import '../../../ui/theme/theme.dart';

/// 复刻 Telegram 的 32dp 菜单胶囊和三线到叉形的变换。
class BotMenuButton extends StatefulWidget {
  const BotMenuButton({
    required this.label,
    required this.open,
    required this.onTap,
    super.key,
  });
  final String label;
  final bool open;
  final VoidCallback onTap;

  @override
  State<BotMenuButton> createState() => _BotMenuButtonState();
}

class _BotMenuButtonState extends State<BotMenuButton> {
  final _pressed = ValueNotifier(false);
  @override
  void dispose() {
    _pressed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 8, bottom: 6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 120),
        child: TgRowInteraction(
          label: widget.label,
          onTap: widget.onTap,
          highlight: _pressed,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: widget.open ? 1 : 0),
            duration: Duration(
              milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 200,
            ),
            curve: Curves.easeOutQuad,
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 34, end: 10),
                child: Center(
                  widthFactor: 1,
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tg.text(
                      15,
                      color: const Color(0xffffffff),
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
            builder: (context, t, child) => CustomPaint(
              painter: _MenuPainter(
                t,
                p.chat.composer.send.withAlpha(255),
                _pressed,
                Directionality.of(context),
              ),
              child: SizedBox(height: 32, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuPainter extends CustomPainter {
  _MenuPainter(this.t, this.fill, this.pressed, this.direction)
    : super(repaint: pressed);
  final double t;
  final Color fill;
  final ValueNotifier<bool> pressed;
  final TextDirection direction;
  @override
  void paint(Canvas canvas, Size size) {
    final bounds = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(16),
    );
    final paint = Paint()..color = fill;
    canvas.drawRRect(bounds, paint);
    if (pressed.value) {
      canvas.drawRRect(bounds, paint..color = const Color(0x24000000));
    }
    canvas.save();
    canvas.translate(
      direction == TextDirection.rtl ? size.width - 14 - t : 14 - t,
      16,
    );
    canvas.translate(9, 0);
    canvas.rotate(3 * math.pi / 4 * t);
    canvas.translate(-9, 0);
    paint
      ..color = const Color(0xffffffff)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(2 - t, 0), Offset(16 + t, 0), paint);
    final a = Offset(2 + 7 * t, 5 + 3 * t);
    final b = Offset(16 - 7 * t, 5 - 5.5 * t);
    canvas.drawLine(a, b, paint);
    canvas.drawLine(Offset(a.dx, -a.dy), Offset(b.dx, -b.dy), paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MenuPainter old) =>
      old.t != t || old.fill != fill || old.direction != direction;
}


/// 复刻 Telegram Desktop 输入栏右侧 `[ / ]` 机器人指令图标键，避免占用左侧输入空间。
class DesktopBotCommandButton extends StatefulWidget {
  const DesktopBotCommandButton({
    required this.label,
    required this.active,
    required this.color,
    required this.activeColor,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool active;
  final Color color, activeColor;
  final VoidCallback onTap;

  @override
  State<DesktopBotCommandButton> createState() =>
      _DesktopBotCommandButtonState();
}

class _DesktopBotCommandButtonState extends State<DesktopBotCommandButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tint = widget.active || _hovered ? widget.activeColor : widget.color;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: SizedBox(
        width: 38,
        height: 46,
        child: TgButton(
          label: widget.label,
          padding: EdgeInsets.zero,
          radius: 19,
          onPressed: widget.onTap,
          child: Center(
            child: CustomPaint(
              size: const Size.square(22),
              painter: _SlashBoxPainter(tint, filled: widget.active),
            ),
          ),
        ),
      ),
    );
  }
}

class _SlashBoxPainter extends CustomPainter {
  const _SlashBoxPainter(this.color, {required this.filled});
  final Color color;
  final bool filled;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(2, 2, 18, 18),
      const Radius.circular(5),
    );
    if (filled) {
      canvas.drawRRect(rect, Paint()..color = color.withValues(alpha: 0.16));
    }
    final stroke = Paint()
      ..isAntiAlias = true
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    canvas.drawRRect(rect, stroke);
    canvas.drawLine(const Offset(13, 6.5), const Offset(9, 15.5), stroke);
  }

  @override
  bool shouldRepaint(_SlashBoxPainter old) =>
      old.color != color || old.filled != filled;
}
