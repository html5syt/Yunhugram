import 'package:flutter/painting.dart';

/// 保留上次排好的文字。内容、样式和可用宽度都未改变时直接使用。
class TgTextLayout {
  TgTextLayout({this._singleLine = true});

  final bool _singleLine;
  late final TextPainter _painter = _newPainter();
  Map<Color, TextPainter>? _tints;
  _TextLayoutKey? _key;

  TextPainter _newPainter() => TextPainter(
    maxLines: _singleLine ? 1 : null,
    ellipsis: _singleLine ? '…' : null,
  );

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
    _clearTints();
    _shape(_painter, key, style);
  }

  void _shape(TextPainter painter, _TextLayoutKey key, TextStyle style) {
    painter
      ..text = TextSpan(text: key.text, style: style)
      ..textDirection = key.direction
      ..textScaler = key.scale
      ..locale = key.locale
      ..layout(maxWidth: key.maxWidth);
  }

  /// 同一份文字的状态配色只在首次使用时排版，不改变行的位置和尺寸。
  void paint(Canvas canvas, Offset offset, {Color? color}) {
    final key = _key!;
    if (color == null || color == key.style.color) {
      _painter.paint(canvas, offset);
      return;
    }
    final painter = (_tints ??= {}).putIfAbsent(color, () {
      final painter = _newPainter();
      _shape(painter, key, key.style.copyWith(color: color));
      return painter;
    });
    painter.paint(canvas, offset);
  }

  void _clearTints() {
    _tints?.values.forEach((painter) => painter.dispose());
    _tints?.clear();
  }

  void dispose() {
    _clearTints();
    _painter.dispose();
  }
}

typedef _TextLayoutKey = ({
  String text,
  TextStyle style,
  TextScaler scale,
  TextDirection direction,
  Locale? locale,
  double maxWidth,
});

typedef CellEnvironment = ({
  TextScaler scale,
  TextDirection direction,
  Locale? locale,
});
