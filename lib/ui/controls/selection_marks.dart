import 'package:flutter/widgets.dart';

import '../motion.dart';
import '../theme/theme.dart';

/// 复刻 Telegram 单选圆环（选中时外环高亮、内圆平滑弹性缩放，不依赖系统组件库）。
class TgRadioMark extends StatelessWidget {
  const TgRadioMark({required this.selected, this.color, super.key});

  final bool selected;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final active = color ?? palette.accentText;
    final idle = palette.secondaryText.withValues(alpha: 0.55);
    final duration = TgMotion.of(context, TgMotion.control);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: selected ? 1.0 : 0.0),
      duration: duration,
      curve: TgMotion.easeOutQuint,
      builder: (_, t, _) => CustomPaint(
        size: const Size.square(20),
        painter: _TgRadioPainter(
          progress: t,
          activeColor: active,
          idleColor: idle,
        ),
      ),
    );
  }
}

class _TgRadioPainter extends CustomPainter {
  const _TgRadioPainter({
    required this.progress,
    required this.activeColor,
    required this.idleColor,
  });

  final double progress;
  final Color activeColor, idleColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2 - 1.5;
    final ringColor = Color.lerp(idleColor, activeColor, progress)!;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..isAntiAlias = true
        ..color = ringColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
    if (progress > 0.01) {
      canvas.drawCircle(
        center,
        (radius - 3.6) * progress,
        Paint()
          ..isAntiAlias = true
          ..color = activeColor,
      );
    }
  }

  @override
  bool shouldRepaint(_TgRadioPainter old) =>
      old.progress != progress ||
      old.activeColor != activeColor ||
      old.idleColor != idleColor;
}

/// 复刻 Telegram 复选框（圆角方框填充动画与逐段勾线绘制，不依赖系统组件库）。
class TgCheckboxMark extends StatelessWidget {
  const TgCheckboxMark({required this.checked, this.color, super.key});

  final bool checked;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final active = color ?? palette.accentText;
    final idle = palette.secondaryText.withValues(alpha: 0.55);
    final duration = TgMotion.of(context, TgMotion.control);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: checked ? 1.0 : 0.0),
      duration: duration,
      curve: TgMotion.easeOutQuint,
      builder: (_, t, _) => CustomPaint(
        size: const Size.square(20),
        painter: _TgCheckboxPainter(
          progress: t,
          activeColor: active,
          idleColor: idle,
        ),
      ),
    );
  }
}

class _TgCheckboxPainter extends CustomPainter {
  const _TgCheckboxPainter({
    required this.progress,
    required this.activeColor,
    required this.idleColor,
  });

  final double progress;
  final Color activeColor, idleColor;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(1.5, 1.5, size.width - 3, size.height - 3),
      const Radius.circular(4.5),
    );
    if (progress > 0.01) {
      canvas.drawRRect(
        rect,
        Paint()
          ..isAntiAlias = true
          ..color = activeColor.withValues(alpha: progress),
      );
    }
    canvas.drawRRect(
      rect,
      Paint()
        ..isAntiAlias = true
        ..color = Color.lerp(idleColor, activeColor, progress)!
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );
    if (progress > 0.15) {
      final tickT = ((progress - 0.15) / 0.85).clamp(0.0, 1.0);
      final p0 = Offset(size.width * 0.27, size.height * 0.52);
      final p1 = Offset(size.width * 0.43, size.height * 0.68);
      final p2 = Offset(size.width * 0.74, size.height * 0.34);
      final path = Path()..moveTo(p0.dx, p0.dy);
      if (tickT <= 0.45) {
        final s = tickT / 0.45;
        path.lineTo(
          p0.dx + (p1.dx - p0.dx) * s,
          p0.dy + (p1.dy - p0.dy) * s,
        );
      } else {
        final s = (tickT - 0.45) / 0.55;
        path
          ..lineTo(p1.dx, p1.dy)
          ..lineTo(
            p1.dx + (p2.dx - p1.dx) * s,
            p1.dy + (p2.dy - p1.dy) * s,
          );
      }
      canvas.drawPath(
        path,
        Paint()
          ..isAntiAlias = true
          ..color = const Color(0xffffffff)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  @override
  bool shouldRepaint(_TgCheckboxPainter old) =>
      old.progress != progress ||
      old.activeColor != activeColor ||
      old.idleColor != idleColor;
}
