import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import 'theme/theme.dart';

/// 自绘圆形进度，只有动画绘制区域重绘。
class TgProgress extends StatefulWidget {
  const TgProgress({this.size = 24, this.color, super.key});
  final double size;
  final Color? color;
  @override
  State<TgProgress> createState() => _TgProgressState();
}

class _TgProgressState extends State<TgProgress>
    with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeOf(context)?.disableAnimations == true) {
      _animation.value = 0;
    } else if (!_animation.isAnimating) {
      _animation.repeat();
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: widget.size,
    child: RepaintBoundary(
      child: CustomPaint(
        painter: _ProgressPainter(
          _animation,
          widget.color ?? TgTheme.of(context).floating.fill,
        ),
      ),
    ),
  );
}

class _ProgressPainter extends CustomPainter {
  _ProgressPainter(this.animation, this.color) : super(repaint: animation);
  final Animation<double> animation;
  final Color color;
  final Paint _paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2
    ..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas canvas, Size size) {
    // 原版每两秒旋转一圈，弧长每半秒交替收缩和增长。
    final elapsed = 4 * animation.value;
    final cycle = elapsed.floor();
    final phase = 2 * (elapsed - cycle);
    final sweep = phase < 1
        ? 4 - 270 * (1 - phase) * (1 - phase)
        : 4 + 266 * (phase - 1) * (phase - 1);
    final start = 180 * elapsed + 270 * cycle;
    _paint.color = color;
    canvas.drawArc(
      (Offset.zero & size).deflate(2),
      (start % 360) * math.pi / 180,
      sweep * math.pi / 180,
      false,
      _paint,
    );
  }

  @override
  bool shouldRepaint(_ProgressPainter old) => old.color != color;
}
