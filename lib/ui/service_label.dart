import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'painting/text_layout.dart';
import 'theme.dart';

/// 用同一个画布绘制聊天中的单行系统标签和圆角底色。
class TgServiceLabel extends LeafRenderObjectWidget {
  const TgServiceLabel(this.label, {this.heading = false, super.key});

  final String label;
  final bool heading;

  void _configure(BuildContext context, RenderServiceLabel box) =>
      box.configure(label, heading, (
        scale: MediaQuery.textScalerOf(context),
        direction: Directionality.of(context),
        locale: Localizations.maybeLocaleOf(context),
      ));

  @override
  RenderServiceLabel createRenderObject(BuildContext context) {
    final box = RenderServiceLabel();
    _configure(context, box);
    return box;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderServiceLabel renderObject,
  ) => _configure(context, renderObject);
}

/// 缓存文字排版与底色边界，滚动时直接绘制。
class RenderServiceLabel extends RenderBox {
  static final _style = Tg.text(
    14,
    color: Tg.background,
    weight: FontWeight.w500,
  );
  static const _sideInset = 15.0;
  static const _textTop = 7.0;
  static const _backgroundTop = 4.0;
  static const _backgroundSide = 8.0;
  static const _radius = Radius.circular(11);
  // 先沿用原版低性能模式的纯色底，不从壁纸截取图案。
  final _paint = Paint()..color = const Color(0x2d000000);
  final _text = TgTextLayout();
  late String _label;
  late bool _heading;
  late CellEnvironment _environment;
  bool _configured = false;
  late Offset _textOffset;
  late RRect _background;

  void configure(String label, bool heading, CellEnvironment environment) {
    if (!_configured || _label != label || _environment != environment) {
      markNeedsLayout();
    }
    if (!_configured ||
        _label != label ||
        _heading != heading ||
        _environment.direction != environment.direction) {
      markNeedsSemanticsUpdate();
    }
    _label = label;
    _heading = heading;
    _environment = environment;
    _configured = true;
  }

  @override
  void performLayout() {
    _text.layout(
      _label,
      _style,
      _environment,
      constraints.maxWidth - _sideInset * 2,
    );
    final textHeight = _text.height.ceilToDouble();
    size = constraints.constrain(
      Size(
        constraints.hasBoundedWidth
            ? constraints.maxWidth
            : _text.width + _sideInset * 2,
        textHeight + _textTop * 2,
      ),
    );
    _textOffset = Offset((size.width - _text.width) / 2, _textTop);
    _background = RRect.fromRectAndRadius(
      Rect.fromLTRB(
        _textOffset.dx - _backgroundSide,
        _backgroundTop,
        size.width - _textOffset.dx + _backgroundSide,
        textHeight + _textTop * 2 - _backgroundTop,
      ),
      _radius,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    canvas.drawRRect(_background.shift(offset), _paint);
    _text.paint(canvas, offset + _textOffset);
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..isHeader = _heading
      ..headingLevel = _heading ? 2 : 0
      ..label = _label
      ..textDirection = _environment.direction;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }
}
