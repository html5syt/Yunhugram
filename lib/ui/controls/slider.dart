import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../theme/theme.dart';

/// 复刻 Telegram 设置页滑动条（用于消息字号与气泡圆角调节），纯自绘不依赖系统组件库。
class TgSlider extends StatelessWidget {
  const TgSlider({
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.semanticLabel,
    this.semanticValue,
    super.key,
  });

  final double value, min, max;
  final int? divisions;
  final String? semanticLabel;
  final String? semanticValue;
  final ValueChanged<double>? onChanged;

  double _snap(double raw) {
    final clamped = raw.clamp(min, max);
    if (divisions == null || divisions! <= 0) return clamped;
    final step = (max - min) / divisions!;
    final index = ((clamped - min) / step).round();
    return (min + index * step).clamp(min, max);
  }

  void _updateFromLocal(double dx, double width) {
    final cb = onChanged;
    if (cb == null || width <= 24) return;
    final t = ((dx - 12) / (width - 24)).clamp(0.0, 1.0);
    final next = _snap(min + t * (max - min));
    if (next != value) cb(next);
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final ratio = max <= min ? 0.0 : ((value - min) / (max - min)).clamp(0.0, 1.0);
    final step = divisions == null || divisions! <= 0
        ? 1.0
        : (max - min) / divisions!;
    final nextUp = _snap(value + step);
    final nextDown = _snap(value - step);
    return Semantics(
      label: semanticLabel,
      value: semanticValue ?? value.round().toString(),
      increasedValue: nextUp.round().toString(),
      decreasedValue: nextDown.round().toString(),
      slider: true,
      onIncrease: onChanged == null ? null : () => onChanged!(nextUp),
      onDecrease: onChanged == null ? null : () => onChanged!(nextDown),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.isFinite ? constraints.maxWidth : 240.0;
          return MouseRegion(
            cursor: onChanged == null
                ? MouseCursor.defer
                : SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _updateFromLocal(d.localPosition.dx, width),
              onHorizontalDragStart: (d) =>
                  _updateFromLocal(d.localPosition.dx, width),
              onHorizontalDragUpdate: (d) =>
                  _updateFromLocal(d.localPosition.dx, width),
              child: SizedBox(
                width: width,
                height: 36,
                child: CustomPaint(
                  painter: _TgSliderPainter(
                    ratio: ratio,
                    activeColor: palette.accentText,
                    inactiveColor: palette.divider,
                    thumbColor: palette.accentText,
                    divisions: divisions,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _TgSliderPainter extends CustomPainter {
  const _TgSliderPainter({
    required this.ratio,
    required this.activeColor,
    required this.inactiveColor,
    required this.thumbColor,
    this.divisions,
  });

  final double ratio;
  final Color activeColor, inactiveColor, thumbColor;
  final int? divisions;

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 12.0;
    final y = size.height / 2;
    final trackW = math.max(1.0, size.width - pad * 2);
    final thumbX = pad + trackW * ratio;

    final trackPaint = Paint()
      ..color = inactiveColor
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(pad, y), Offset(pad + trackW, y), trackPaint);

    final activePaint = Paint()
      ..color = activeColor
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(pad, y), Offset(thumbX, y), activePaint);

    if (divisions != null && divisions! > 1 && divisions! <= 16) {
      final dotPaint = Paint();
      for (var i = 0; i <= divisions!; i++) {
        final t = i / divisions!;
        final dx = pad + trackW * t;
        dotPaint.color = t <= ratio ? activeColor : inactiveColor;
        canvas.drawCircle(Offset(dx, y), 2.5, dotPaint);
      }
    }

    canvas.drawCircle(
      Offset(thumbX, y),
      9.5,
      Paint()..color = thumbColor.withValues(alpha: 0.16),
    );
    canvas.drawCircle(
      Offset(thumbX, y),
      7.0,
      Paint()..color = thumbColor,
    );
  }

  @override
  bool shouldRepaint(_TgSliderPainter old) =>
      old.ratio != ratio ||
      old.activeColor != activeColor ||
      old.inactiveColor != inactiveColor ||
      old.thumbColor != thumbColor ||
      old.divisions != divisions;
}
