import 'dart:math' as math;
import 'package:flutter/rendering.dart';
import '../../ui/painting/text_layout.dart';
import '../../ui/theme.dart';
import 'bubble_outline.dart';
import 'wallpaper_gradient.dart';

typedef BubbleData = ({
  String body,
  String sender,
  String time,
  bool outgoing,
  bool dimmed,
  bool joinAbove,
  bool joinBelow,
});

typedef _BubbleLayout = ({
  double height,
  Offset text,
  Offset sender,
  Offset time,
  Path outline,
});

/// 测量和绘制使用同一份布局结果。最后一行放不下时间时才另起一行。
class RenderMessageBubble extends RenderBox {
  BubbleData? _data;
  late CellEnvironment _env;
  final _body = TgTextLayout(singleLine: false),
      _sender = TgTextLayout(),
      _time = TgTextLayout();
  final _paint = Paint();
  static const _side = 11.0, _top = 7.0, _bottom = 5.0, _gap = 8.0;
  TgBubbleColors? _colors;
  late Color _senderColor, _dimmedColor;
  WallpaperGradient? _surface;
  _BubbleLayout? _layout;
  double? _width;

  // 固定配色可缓存整行。共享渐变随滚动位置取色，不能缓存整行。
  @override
  bool get isRepaintBoundary => _surface == null;

  void configureColors(
    TgBubbleColors colors, {
    required Color sender,
    required Color dimmed,
    WallpaperGradient? surface,
  }) {
    if (_colors == colors &&
        _senderColor == sender &&
        _dimmedColor == dimmed &&
        _surface == surface) {
      return;
    }
    final wasBoundary = isRepaintBoundary;
    _colors = colors;
    _senderColor = sender;
    _dimmedColor = dimmed;
    _surface = surface;
    if (wasBoundary != isRepaintBoundary) markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  void configure(BubbleData data, CellEnvironment env) {
    if (_data == data && _env == env) return;
    _data = data;
    _env = env;
    _layout = null;
    markNeedsLayout();
    markNeedsSemanticsUpdate();
  }

  _BubbleLayout _measure(
    double width,
    TgTextLayout body,
    TgTextLayout sender,
    TgTextLayout time,
  ) {
    final data = _data!;
    final maxText = math.max(
      0.0,
      math.min(width - 40.0, width * .84 - _side * 2),
    );
    final hasSender = data.sender.isNotEmpty;
    sender.layout(
      data.sender,
      Tg.text(14, weight: FontWeight.w500),
      _env,
      maxText,
    );
    time.layout(data.time, Tg.text(12), _env, maxText);
    body.layout(data.body, Tg.text(16), _env, maxText);
    final lines = body.lines;
    final lastLine = lines.isEmpty ? 0.0 : lines.last.width;
    // 从右向左书写时，时间另起一行，避免与文字重叠。
    final inline =
        _env.direction == TextDirection.ltr &&
        (lines.isEmpty || lines.last.left < 1) &&
        lastLine + _gap + time.width <= maxText;
    final textWidth = math.max(
      math.max(body.width, sender.width),
      inline ? lastLine + _gap + time.width : time.width,
    );
    final bubbleWidth = math.min(width, textWidth + _side * 2);
    final x = data.outgoing
        ? math.max(0.0, width - bubbleWidth - 8.0)
        : math.min(8.0, math.max(0.0, width - bubbleWidth));
    final y = data.joinAbove ? 1.0 : 3.0;
    final textY = y + _top + (hasSender ? sender.height + 2 : 0);
    final bodyEnd = textY + body.height;
    final timeY = inline
        ? math.max(textY, bodyEnd - time.height + 1)
        : bodyEnd + 1;
    final bottom = math.max(bodyEnd, timeY + time.height) + _bottom;
    return (
      height: bottom + (data.joinBelow ? 1 : 3),
      text: Offset(x + _side, textY),
      sender: Offset(x + _side, y + _top),
      time: Offset(x + bubbleWidth - _side - time.width, timeY),
      outline: bubbleOutline(
        Rect.fromLTRB(x, y, x + bubbleWidth, bottom),
        outgoing: data.outgoing,
        joinedAbove: data.joinAbove,
        joinedBelow: data.joinBelow,
      ),
    );
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final width = constraints.maxWidth;
    if (_width == width && _layout != null) {
      return constraints.constrain(Size(width, _layout!.height));
    }
    final body = TgTextLayout(singleLine: false);
    final sender = TgTextLayout();
    final time = TgTextLayout();
    try {
      return constraints.constrain(
        Size(width, _measure(width, body, sender, time).height),
      );
    } finally {
      body.dispose();
      sender.dispose();
      time.dispose();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    if (_width != width || _layout == null) {
      _layout = _measure(width, _body, _sender, _time);
      _width = width;
    }
    size = constraints.constrain(Size(width, _layout!.height));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas, layout = _layout!, data = _data!;
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.clipRect(Offset.zero & size);
    final colors = _colors!;
    if (_surface case final surface?) {
      surface.paintBubble(canvas, this, layout.outline, colors.gradient!);
    } else {
      canvas.drawPath(layout.outline, _paint..color = colors.fill);
    }
    if (data.sender.isNotEmpty) {
      _sender.paint(canvas, layout.sender, color: _senderColor);
    }
    _body.paint(
      canvas,
      layout.text,
      color: data.dimmed ? _dimmedColor : colors.text,
    );
    _time.paint(canvas, layout.time, color: colors.time);
    canvas.restore();
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    final data = _data!;
    config.isSemanticBoundary = true;
    config.textDirection = _env.direction;
    config.label = [
      if (data.sender.isNotEmpty) data.sender,
      data.body,
      data.time,
    ].join(', ');
  }

  @override
  void dispose() {
    _sender.dispose();
    _body.dispose();
    _time.dispose();
    super.dispose();
  }
}
