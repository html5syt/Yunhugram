part of 'floating_button.dart';

/// 按原版登录页尺寸绘制带圆角端点的下一步箭头。
void paintTgLoginArrow(Canvas canvas, Offset center, Color color) {
  const wing = 9 * math.sqrt1_2;
  final start = center.translate(-7, 0), tip = center.translate(7, 0);
  final paint = Paint()
    ..color = color
    ..strokeWidth = 2
    ..strokeCap = StrokeCap.round;
  canvas.drawLine(start, tip, paint);
  canvas.drawLine(tip, tip.translate(-wing, -wing), paint);
  canvas.drawLine(tip, tip.translate(-wing, wing), paint);
}

/// 只重绘按钮，不为底色、图案和圆弧各建一层控件。
class _FloatingButtonPainter extends CustomPainter {
  _FloatingButtonPainter(this.state, this.glyph, this.reduceMotion, this.colors)
    : super(repaint: state._repaint);

  final _TgFloatingButtonState state;
  final TgFloatingGlyph? glyph;
  final bool reduceMotion;
  final TgFloatingColors colors;
  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final progress = state._progress.value;
    final scale = state._scale.value;
    canvas.save();
    _scaleFrom(canvas, center, scale);
    canvas.drawShadow(
      Path()..addOval(Rect.fromCircle(center: center, radius: radius)),
      const Color(0xff000000),
      .5,
      false,
    );
    _paint
      ..style = PaintingStyle.fill
      ..color = state._pressed.value ? colors.pressed : colors.fill;
    canvas.drawCircle(center, radius, _paint);
    if (state._focused.value) {
      _paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = colors.ink;
      canvas.drawCircle(center, radius - 3, _paint);
    }
    if (progress < 1 && glyph != null) {
      canvas.save();
      _scaleFrom(canvas, center, 1 - .6 * progress);
      glyph!(canvas, center, colors.ink.withValues(alpha: 1 - progress));
      canvas.restore();
    }
    if (progress > 0) {
      _scaleFrom(canvas, center, .4 + .6 * progress);
      _paintProgress(canvas, center, progress);
    }
    canvas.restore();
  }

  void _scaleFrom(Canvas canvas, Offset center, double scale) {
    if (scale == 1) return;
    canvas.translate(center.dx, center.dy);
    canvas.scale(scale);
    canvas.translate(-center.dx, -center.dy);
  }

  /// 原版圆弧每半秒伸缩一次，关闭动画时保留静止的圆弧。
  void _paintProgress(Canvas canvas, Offset center, double opacity) {
    final seconds = reduceMotion ? .25 : state._rotation.value * 4;
    final phase = seconds % 1;
    final growing = phase >= .5;
    final x = growing ? phase * 2 - 1 : 1 - phase * 2;
    final sweep = growing ? 4 + 266 * x * x : 4 - 270 * x * x;
    final angle = (seconds * 180 + seconds.floor() * 270) % 360;
    _paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = colors.ink.withValues(alpha: opacity);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: 9),
      angle * math.pi / 180,
      sweep * math.pi / 180,
      false,
      _paint,
    );
  }

  @override
  bool shouldRepaint(_FloatingButtonPainter oldDelegate) =>
      oldDelegate.glyph != glyph ||
      oldDelegate.colors != colors ||
      oldDelegate.reduceMotion != reduceMotion;
}
