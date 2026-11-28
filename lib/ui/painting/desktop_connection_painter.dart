part of '../desktop_connection_badge.dart';

const _desktopStatusWidth = 44.0;

/// 按原版遮罩绘制两端和中段。转动与伸缩共用一个绘制层。
class _DesktopConnectionPainter extends CustomPainter {
  _DesktopConnectionPainter({
    required Listenable repaint,
    required this.slide,
    required this.expand,
    required this.spin,
    required this.images,
    required this.text,
    required this.fill,
    required this.ink,
    required this.direction,
    required this.reduced,
  }) : super(repaint: repaint);

  final AnimationController slide, expand, spin;
  final List<TgCellImage> images;
  final TextPainter text;
  final Color fill, ink;
  final TextDirection direction;
  final bool reduced;
  final _brush = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    if (slide.value == 0) return;
    final width =
        _desktopStatusWidth +
        math.max(0, size.width - _desktopStatusWidth) * expand.value;
    final rtl = direction == TextDirection.rtl;
    final x = rtl ? size.width - width : 0.0;
    final center = rtl ? width - 22 : 22.0;
    final middle = width - _desktopStatusWidth;
    final leftCap = Rect.fromLTWH(2, 2, 20, 40);
    final rightCap = Rect.fromLTWH(width - 22, 2, 20, 40);
    final body = Rect.fromLTWH(22, 2, middle, 40);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(x, (size.height - 2) * (1 - slide.value));
    for (var i = 0; i < 6; i += 3) {
      final tint = i == 0 ? const Color(0xff000000) : fill;
      images[i].paint(canvas, leftCap, tint: tint);
      images[i + 1].paint(canvas, rightCap, tint: tint);
      if (middle > 0) {
        images[i + 2].paint(canvas, body, tint: tint, fit: BoxFit.fill);
      }
    }
    if (middle > 36) {
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(40, 2, middle - 36, 40));
      text.paint(canvas, Offset(rtl ? width - 40 - text.width : 40, 13));
      canvas.restore();
    }
    _drawArc(canvas, center);
    canvas.restore();
  }

  /// 旋转周期为 1 秒，按原版 3 秒节奏伸缩圆弧。
  void _drawArc(Canvas canvas, double center) {
    const minimum = 1 / 16, maximum = 3 / 4;
    final time = spin.lastElapsedDuration?.inMicroseconds ?? 0;
    final phase = (time % 3000000) / 1000000;
    final grow = _sine(phase - .5) * (maximum - minimum);
    final shrink = _sine(phase - 2) * (maximum - minimum);
    final start = reduced
        ? -.25
        : (time % 1000000) / 1000000 +
              (time ~/ 3000000) * (maximum - minimum) +
              grow;
    final length = reduced ? maximum : minimum + grow - shrink;
    canvas.drawArc(
      Rect.fromCircle(center: Offset(center, 22), radius: 9),
      2 * math.pi * (start % 1),
      -2 * math.pi * length,
      false,
      _brush
        ..color = ink
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );
  }

  double _sine(double t) => (1 - math.cos(math.pi * t.clamp(0, 1))) / 2;

  @override
  bool shouldRepaint(_DesktopConnectionPainter oldDelegate) => true;
}
