import 'package:flutter/painting.dart';

/// 保留上次排好的文字。内容、样式和可用宽度都未改变时直接使用。
class TgTextLayout {
  TgTextLayout({bool singleLine = true})
    : _painter = TextPainter(
        maxLines: singleLine ? 1 : null,
        ellipsis: singleLine ? '…' : null,
      );

  final TextPainter _painter;
  ({
    String text,
    TextStyle style,
    TextScaler scale,
    TextDirection direction,
    Locale? locale,
    double maxWidth,
  })?
  _key;

  double get width => _painter.width;
  double get height => _painter.height;
  double get alphabeticBaseline =>
      _painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
  List<LineMetrics> get lines => _painter.computeLineMetrics();

  void layout(String text, TextStyle style, CellEnvironment env, double width) {
    final maxWidth = width.clamp(0.0, double.infinity);
    final key = (
      text: text,
      style: style,
      scale: env.scale,
      direction: env.direction,
      locale: env.locale,
      maxWidth: maxWidth,
    );
    if (_key == key) return;
    _key = key;
    _painter
      ..text = TextSpan(text: text, style: style)
      ..textDirection = env.direction
      ..textAlign = TextAlign.start
      ..textScaler = env.scale
      ..locale = env.locale
      ..layout(maxWidth: maxWidth);
  }

  void paint(Canvas canvas, Offset offset) => _painter.paint(canvas, offset);
  void dispose() => _painter.dispose();
}

typedef CellEnvironment = ({
  TextScaler scale,
  TextDirection direction,
  Locale? locale,
});
