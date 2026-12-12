import 'package:flutter/widgets.dart';

import '../../../ui/button.dart';
import '../../../ui/painting/desktop_text.dart';
import '../../../ui/theme/theme.dart';

/// 机器人指令按钮：未选中时显示紧凑的 `/` 图标键，已选中指令时显示可取消的指令标签。
class BotMenuButton extends StatelessWidget {
  const BotMenuButton({
    required this.label,
    required this.open,
    required this.onTap,
    this.selected = false,
    super.key,
  });

  final String label;
  final bool open;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final accent = p.chat.composer.send;
    final idle = p.chat.composer.hint;
    if (selected) {
      return Padding(
        padding: const EdgeInsetsDirectional.only(start: 6, end: 2, bottom: 6),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 136),
          child: TgButton(
            label: label,
            radius: 16,
            padding: EdgeInsets.zero,
            highlightColor: accent.withValues(alpha: 0.22),
            onPressed: onTap,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: accent.withValues(alpha: 0.35),
                  width: 1,
                ),
              ),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(8, 3, 6, 3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tg.text(
                          13,
                          color: accent,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    TgIcon('miniplayer_close', size: 14, color: accent),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return SizedBox(
      width: 42,
      height: 44,
      child: TgButton(
        label: label,
        padding: EdgeInsets.zero,
        radius: 21,
        highlightColor: p.bar.selector,
        onPressed: onTap,
        child: Center(
          child: CustomPaint(
            size: const Size.square(24),
            painter: _SlashBoxPainter(open ? accent : idle, filled: open),
          ),
        ),
      ),
    );
  }
}

/// 桌面端输入栏右侧 `[ / ]` 机器人指令按钮，选中指令时显示清晰激活态或可取消标签。
class DesktopBotCommandButton extends StatefulWidget {
  const DesktopBotCommandButton({
    required this.label,
    required this.active,
    required this.color,
    required this.activeColor,
    required this.onTap,
    this.selected = false,
    super.key,
  });

  final String label;
  final bool active;
  final bool selected;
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
    final tint = widget.active || widget.selected || _hovered
        ? widget.activeColor
        : widget.color;
    if (widget.selected) {
      return MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Padding(
          padding: const EdgeInsetsDirectional.only(end: 4, bottom: 9),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 140),
            child: TgButton(
              label: widget.label,
              padding: EdgeInsets.zero,
              radius: 14,
              onPressed: widget.onTap,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: widget.activeColor.withValues(
                    alpha: _hovered ? 0.22 : 0.14,
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(9, 4, 6, 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tgDesktopText(
                            12,
                            widget.activeColor,
                            semibold: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      TgIcon(
                        'miniplayer_close',
                        size: 13,
                        color: widget.activeColor,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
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
    final s = size.shortestSide;
    final inset = s * 0.085;
    final box = s - inset * 2;
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(inset, inset, box, box),
      Radius.circular(s * 0.25),
    );
    if (filled) {
      canvas.drawRRect(rect, Paint()..color = color.withValues(alpha: 0.16));
    }
    final stroke = Paint()
      ..isAntiAlias = true
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.08
      ..strokeCap = StrokeCap.round;
    canvas.drawRRect(rect, stroke);
    canvas.drawLine(
      Offset(s * 0.59, s * 0.28),
      Offset(s * 0.41, s * 0.72),
      stroke,
    );
  }

  @override
  bool shouldRepaint(_SlashBoxPainter old) =>
      old.color != color || old.filled != filled;
}
