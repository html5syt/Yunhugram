import 'package:flutter/widgets.dart';

/// 菜单与输入条共用的 Telegram 原版线框图标，在桌面端与移动端保持完全一致的视觉语义。
enum TgMenuGlyph { reply, forward, fullscreen, select }

/// 在给定矩形内绘制统一线宽与圆角的 Telegram 菜单图标。
void paintTgMenuGlyph(
  Canvas canvas,
  Rect rect,
  TgMenuGlyph glyph,
  Color color,
) {
  final s = rect.shortestSide;
  final scale = s / 24.0;
  canvas.save();
  canvas.translate(rect.left + (rect.width - s) / 2, rect.top + (rect.height - s) / 2);
  canvas.scale(scale, scale);

  final stroke = Paint()
    ..isAntiAlias = true
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.9
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  switch (glyph) {
    case TgMenuGlyph.reply:
      final arrow = Path()
        ..moveTo(9.5, 6.2)
        ..lineTo(4.2, 11.2)
        ..lineTo(9.5, 16.2);
      final curve = Path()
        ..moveTo(4.8, 11.2)
        ..lineTo(14.0, 11.2)
        ..cubicTo(17.8, 11.2, 19.8, 13.4, 19.8, 17.6);
      canvas.drawPath(arrow, stroke);
      canvas.drawPath(curve, stroke);
    case TgMenuGlyph.forward:
      final arrow = Path()
        ..moveTo(14.5, 6.2)
        ..lineTo(19.8, 11.2)
        ..lineTo(14.5, 16.2);
      final curve = Path()
        ..moveTo(19.2, 11.2)
        ..lineTo(10.0, 11.2)
        ..cubicTo(6.2, 11.2, 4.2, 13.4, 4.2, 17.6);
      canvas.drawPath(arrow, stroke);
      canvas.drawPath(curve, stroke);
    case TgMenuGlyph.fullscreen:
      final topRight = Path()
        ..moveTo(14.2, 4.8)
        ..lineTo(19.2, 4.8)
        ..lineTo(19.2, 9.8);
      final bottomLeft = Path()
        ..moveTo(9.8, 19.2)
        ..lineTo(4.8, 19.2)
        ..lineTo(4.8, 14.2);
      canvas.drawPath(topRight, stroke);
      canvas.drawPath(bottomLeft, stroke);
      canvas.drawLine(const Offset(19.0, 5.0), const Offset(13.6, 10.4), stroke);
      canvas.drawLine(const Offset(5.0, 19.0), const Offset(10.4, 13.6), stroke);
    case TgMenuGlyph.select:
      canvas.drawCircle(const Offset(12, 12), 8.6, stroke);
      final check = Path()
        ..moveTo(8.4, 12.2)
        ..lineTo(10.9, 14.7)
        ..lineTo(15.8, 9.6);
      canvas.drawPath(check, stroke);
  }
  canvas.restore();
}

/// 移动端菜单与引用横条使用的矢量图标包装控件。
class TgMenuGlyphIcon extends StatelessWidget {
  const TgMenuGlyphIcon(
    this.glyph, {
    required this.color,
    this.size = 22,
    super.key,
  });

  final TgMenuGlyph glyph;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _TgMenuGlyphPainter(glyph, color),
  );
}

class _TgMenuGlyphPainter extends CustomPainter {
  const _TgMenuGlyphPainter(this.glyph, this.color);

  final TgMenuGlyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) =>
      paintTgMenuGlyph(canvas, Offset.zero & size, glyph, color);

  @override
  bool shouldRepaint(_TgMenuGlyphPainter old) =>
      old.glyph != glyph || old.color != color;
}
