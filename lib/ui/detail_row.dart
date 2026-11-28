import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'painting/text_layout.dart';
import 'theme.dart';

/// 按 `TextDetailCell` 直接绘制资料。内容在上，说明在下。
class TgDetailRow extends LeafRenderObjectWidget {
  const TgDetailRow({
    required this.value,
    required this.label,
    this.divider = false,
    super.key,
  });

  final String value, label;
  final bool divider;

  @override
  RenderTgDetailRow createRenderObject(BuildContext context) {
    final box = RenderTgDetailRow();
    updateRenderObject(context, box);
    return box;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderTgDetailRow renderObject,
  ) => renderObject.configure(value, label, divider, (
    scale: MediaQuery.textScalerOf(context),
    direction: Directionality.of(context),
    locale: Localizations.maybeLocaleOf(context),
  ), MediaQuery.devicePixelRatioOf(context));
}

/// 缓存两行文字，尺寸或内容变化时才重新排版。
class RenderTgDetailRow extends RenderBox {
  static const _side = 18.0, _valueTop = 6.0, _labelTop = 32.0;
  static const _valueSize = 16.0, _labelSize = 13.0;
  static final _valueStyle = Tg.text(_valueSize);
  static final _labelStyle = Tg.text(
    _labelSize,
    color: const Color(0xff82868a),
  );
  final _valueText = TgTextLayout(), _labelText = TgTextLayout();
  final _paint = Paint();
  String? _value;
  late String _label;
  late CellEnvironment _env;
  late bool _divider;
  late double _density;

  void configure(
    String value,
    String label,
    bool divider,
    CellEnvironment env,
    double density,
  ) {
    if (_value == value &&
        _label == label &&
        _divider == divider &&
        _env == env &&
        _density == density) {
      return;
    }
    _value = value;
    _label = label;
    _divider = divider;
    _env = env;
    _density = density;
    markNeedsLayout();
    markNeedsSemanticsUpdate();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.constrain(
    Size(
      constraints.maxWidth,
      60 +
          math.max(
            0.0,
            _env.scale.scale(_valueSize) +
                _env.scale.scale(_labelSize) -
                _valueSize -
                _labelSize,
          ) +
          (_divider ? 1 / _density : 0),
    ),
  );

  @override
  void performLayout() {
    size = computeDryLayout(constraints);
    final width = size.width - 2 * _side;
    _valueText.layout(_value!, _valueStyle, _env, width);
    _labelText.layout(_label, _labelStyle, _env, width);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    canvas.drawRect(offset & size, _paint..color = Tg.background);
    _valueText.paint(canvas, offset + Offset(_x(_valueText), _valueTop));
    final labelTop = math.max(_labelTop, _valueTop + _valueText.height + 4);
    _labelText.paint(canvas, offset + Offset(_x(_labelText), labelTop));
    if (_divider) {
      canvas.drawRect(
        Rect.fromLTWH(
          offset.dx + _side,
          offset.dy + size.height - 1 / _density,
          math.max(0, size.width - 2 * _side),
          1 / _density,
        ),
        _paint..color = Tg.divider,
      );
    }
  }

  double _x(TgTextLayout text) => _env.direction == TextDirection.ltr
      ? _side
      : size.width - _side - text.width;

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..textDirection = _env.direction
      ..label = '$_label, $_value';
  }

  @override
  void dispose() {
    _valueText.dispose();
    _labelText.dispose();
    super.dispose();
  }
}
