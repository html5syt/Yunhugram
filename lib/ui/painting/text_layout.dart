import 'package:flutter/painting.dart';

/// 保留上次排好的文字。内容、样式和可用宽度都未改变时直接使用。
class TgTextLayout {
  TgTextLayout({this._singleLine = true}) : _fadeOverflow = false;

  /// 单行文字溢出时在右边渐隐，不插入省略号。
  TgTextLayout.fadingLine() : _singleLine = true, _fadeOverflow = true;

  final bool _singleLine, _fadeOverflow;
  late final TextPainter _painter = _newPainter();
  Map<Color, TextPainter>? _tints;
  _TextLayoutKey? _key;
  bool _isRich = false;

  TextPainter _newPainter() => TextPainter(
    maxLines: _singleLine ? 1 : null,
    ellipsis: _singleLine && !_fadeOverflow ? '…' : null,
    textAlign: _fadeOverflow ? TextAlign.left : TextAlign.start,
  );

  double get width => _fadeOverflow
      ? _painter.width.clamp(0.0, _key!.maxWidth)
      : _painter.width;
  double get height => _painter.height;
  double get alphabeticBaseline =>
      _painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
  List<LineMetrics> get lines => _painter.computeLineMetrics();

  /// 将局部坐标换算为文字偏移量；若点击落在文字区域之外则返回空。
  int? characterOffsetAt(Offset localPosition) {
    if (_key == null) return null;
    if (localPosition.dx < -2 ||
        localPosition.dy < -2 ||
        localPosition.dx > width + 2 ||
        localPosition.dy > height + 2) {
      return null;
    }
    final plain = _painter.text?.toPlainText() ?? '';
    if (plain.isEmpty) return null;
    final pos = _painter.getPositionForOffset(localPosition).offset;
    for (final candidate in [pos, pos - 1]) {
      if (candidate < 0 || candidate >= plain.length) continue;
      final boxes = _painter.getBoxesForSelection(
        TextSelection(baseOffset: candidate, extentOffset: candidate + 1),
      );
      for (final box in boxes) {
        if (box.toRect().inflate(3).contains(localPosition)) {
          return candidate;
        }
      }
    }
    return null;
  }

  void layout(
    String text,
    TextStyle style,
    CellEnvironment env,
    double width, {
    double fadeWidth = 16,
  }) {
    final maxWidth = width.clamp(0.0, double.infinity);
    final key = (
      text: text,
      style: style,
      scale: env.scale,
      direction: env.direction,
      locale: env.locale,
      maxWidth: maxWidth,
      fadeWidth: fadeWidth,
    );
    if (!_isRich && _key == key) return;
    _isRich = false;
    _key = key;
    _clearTints();
    _shape(_painter, key, style);
  }

  /// 为富文本（如气泡内联 Markdown）排版并按源文本、基准样式和宽度缓存。
  void layoutRich(
    String sourceKey,
    TextSpan span,
    TextStyle baseStyle,
    CellEnvironment env,
    double width,
  ) {
    final maxWidth = width.clamp(0.0, double.infinity);
    final key = (
      text: sourceKey,
      style: baseStyle,
      scale: env.scale,
      direction: env.direction,
      locale: env.locale,
      maxWidth: maxWidth,
      fadeWidth: 0.0,
    );
    if (_isRich && _key == key) return;
    _isRich = true;
    _key = key;
    _clearTints();
    _painter
      ..text = span
      ..textDirection = env.direction
      ..textScaler = env.scale
      ..locale = env.locale
      ..layout(maxWidth: maxWidth);
  }

  void _shape(TextPainter painter, _TextLayoutKey key, TextStyle style) {
    painter
      ..text = TextSpan(text: key.text, style: style)
      ..textDirection = key.direction
      ..textScaler = key.scale
      ..locale = key.locale
      ..layout(maxWidth: _fadeOverflow ? double.infinity : key.maxWidth);
  }

  /// 同一份文字的状态配色只在首次使用时排版，不改变行的位置和尺寸。
  void paint(Canvas canvas, Offset offset, {Color? color}) {
    final key = _key!;
    if (_fadeOverflow && _painter.width > key.maxWidth) {
      if (key.maxWidth == 0) return;
      final ink = color ?? key.style.color ?? const Color(0xff000000);
      final painter = (_tints ??= {}).putIfAbsent(ink, () {
        final fade = key.fadeWidth.clamp(0.0, key.maxWidth);
        final shader = LinearGradient(
          colors: [ink, ink.withValues(alpha: 0)],
        ).createShader(Rect.fromLTWH(key.maxWidth - fade, 0, fade, 1));
        final painter = _newPainter();
        _shape(
          painter,
          key,
          key.style.copyWith(foreground: Paint()..shader = shader),
        );
        return painter;
      });
      // 渐隐直接随字形绘制，不创建额外的合成图层。
      canvas.save();
      canvas.translate(offset.dx, offset.dy);
      canvas.clipRect(Rect.fromLTWH(0, 0, key.maxWidth, height));
      painter.paint(canvas, Offset.zero);
      canvas.restore();
      return;
    }
    if (_isRich || color == null || color == key.style.color) {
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
  double fadeWidth,
});

typedef CellEnvironment = ({
  TextScaler scale,
  TextDirection direction,
  Locale? locale,
});
