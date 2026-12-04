import 'dart:math' as math;
import 'dart:ui' show ClipOp, lerpDouble;

import 'package:flutter/widgets.dart';

import '../painting/text_layout.dart';
import '../theme/theme.dart';

/// 按 `OutlineTextContainerView` 绘制边框、缺口和标签。
class TgOutlineFieldPainter extends CustomPainter {
  TgOutlineFieldPainter({
    required this.label,
    required this.colors,
    required this.env,
    required this.density,
    required this.selection,
    required this.title,
    required this.hint,
    required this.caption,
    required Listenable repaint,
  }) : super(repaint: repaint);

  late final _hintStyle = Tg.text(16, color: colors.hint);
  late final _captionStyle = Tg.text(16, color: colors.caption);
  static const _top = 6.0, _labelInset = 14.0, _labelPad = 4.0;
  static const _left = _labelInset - _labelPad;

  final String label;
  final TgOutlineColors colors;
  final CellEnvironment env;
  final double density;
  final Animation<double> selection, title;
  final TgTextLayout hint, caption;
  final _stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;
  final _tint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final maxLabelWidth = size.width - 2 * (_labelInset + _labelPad);
    final progress = title.value;
    hint.layout(label, _hintStyle, env, maxLabelWidth);
    final scale = 1 - progress * .25;
    final labelWidth = hint.width * scale;
    final stroke = lerpDouble(
      math.max(2, (.5 * density).ceil()) / density,
      (1.6667 * density).ceil() / density,
      selection.value,
    )!;
    final rtl = env.direction == TextDirection.rtl;
    _stroke
      ..color = Color.lerp(
        colors.outline,
        colors.activeOutline,
        selection.value,
      )!
      ..strokeWidth = stroke;
    canvas.save();
    if (rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    _drawOutline(canvas, size, labelWidth, stroke, progress);
    canvas.restore();

    final fontSize = env.scale.scale(16);
    final baseline = lerpDouble(
      size.height / 2 + fontSize / 2,
      _top + fontSize / 2 - 1.75,
      progress,
    )!;
    final inset = _labelInset + _labelPad * (1 - scale);
    final offset = Offset(
      rtl ? size.width - inset - labelWidth : inset,
      baseline - hint.alphabeticBaseline * scale,
    );
    if (progress == 1) caption.layout(label, _captionStyle, env, maxLabelWidth);
    _drawLabel(canvas, offset, scale, progress);
  }

  void _drawOutline(
    Canvas canvas,
    Size size,
    double labelWidth,
    double stroke,
    double progress,
  ) {
    if (size.width <= 2 * stroke) return;
    final y = _top + stroke;
    final right = size.width - stroke - _top;
    final outline = RRect.fromLTRBR(
      stroke,
      y,
      size.width - stroke,
      size.height - stroke,
      const Radius.circular(8),
    );
    canvas.save();
    // 剪开顶边再分段绘制，不用背景色盖住描边。
    canvas.clipRect(
      Rect.fromLTRB(
        _left,
        _top,
        size.width - _labelInset - _labelPad,
        y + stroke,
      ),
      clipOp: ClipOp.difference,
      doAntiAlias: false,
    );
    canvas.drawRRect(outline, _stroke);
    canvas.restore();
    if (right <= _left) return;
    final middle = _left + labelWidth / 2;
    final gapEnd = lerpDouble(middle, _left + labelWidth + _left, progress)!;
    final gapStart = lerpDouble(middle + _labelPad, _left, progress)!;
    if (gapEnd < right) {
      canvas.drawLine(Offset(gapEnd, y), Offset(right, y), _stroke);
    }
    canvas.drawLine(
      Offset(_left, y),
      Offset(math.min(gapStart, right), y),
      _stroke,
    );
  }

  void _drawLabel(Canvas canvas, Offset offset, double scale, double progress) {
    final blending = progress > 0 && progress < 1;
    if (blending) {
      // 动画期间只给标签所在的小块换色，文字仍使用已排好的结果。
      canvas.saveLayer(
        (offset & Size(hint.width * scale, hint.height * scale)).inflate(2),
        _tint
          ..colorFilter = ColorFilter.mode(
            Color.lerp(colors.hint, colors.caption, progress)!,
            BlendMode.srcIn,
          ),
      );
    }
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.scale(scale);
    (progress == 1 ? caption : hint).paint(canvas, Offset.zero);
    canvas.restore();
    if (blending) canvas.restore();
  }

  @override
  bool shouldRepaint(TgOutlineFieldPainter oldDelegate) =>
      label != oldDelegate.label ||
      colors != oldDelegate.colors ||
      env != oldDelegate.env ||
      density != oldDelegate.density;
}
