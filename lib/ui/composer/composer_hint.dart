import 'package:flutter/widgets.dart';

import '../painting/text_layout.dart';

/// 仿照 Telegram 输入框占位提示，在聚焦和输入时平滑右移并淡出。
class TgComposerHint extends CustomPainter {
  TgComposerHint({
    required this.hint,
    required this.visibility,
    required this.focusShift,
    required this.layout,
    required this.environment,
    required this.style,
    required this.padding,
    required this.color,
    required this.focusedColor,
    required Listenable changes,
  }) : super(repaint: changes);

  final String hint;
  final Animation<double> visibility;
  final Animation<double> focusShift;
  final TgTextLayout layout;
  final CellEnvironment environment;
  final TextStyle style;
  final EdgeInsetsDirectional padding;
  final Color color;
  final Color? focusedColor;

  @override
  void paint(Canvas canvas, Size size) {
    final alpha = visibility.value.clamp(0.0, 1.0);
    if (alpha <= 0.005) return;
    final desktop = focusedColor != null;
    final start = padding.start + (desktop ? 2 : 0);
    final end = padding.end + (desktop ? 2 : 0);
    final available = size.width - start - end;
    if (available <= 0) return;
    layout.layout(hint, style, environment, available);
    final focused = focusShift.value.clamp(0.0, 1.0);
    final baseColor = Color.lerp(color, focusedColor ?? color, focused) ?? color;
    final paintColor = baseColor.withValues(alpha: baseColor.a * alpha);
    final slide = (desktop ? 4.0 * focused : 0.0) + 14.0 * (1.0 - alpha);
    final rtl = environment.direction == TextDirection.rtl;
    final x = rtl
        ? size.width - start - layout.width - slide
        : start + slide;
    final y = desktop
        ? padding.top
        : size.height - padding.bottom - layout.height;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    layout.paint(canvas, Offset(x, y), color: paintColor);
    canvas.restore();
  }

  @override
  bool shouldRepaint(TgComposerHint old) =>
      old.hint != hint ||
      old.environment != environment ||
      old.visibility != visibility ||
      old.focusShift != focusShift ||
      old.style != style ||
      old.padding != padding ||
      old.color != color ||
      old.focusedColor != focusedColor;
}
