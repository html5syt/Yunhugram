import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// 直接给绘制内容着色，不在动画帧中重新生成子控件或重新排版。
/// 若子内容已使用当前颜色，可以跳过滤镜。
class TgAnimatedTint extends SingleChildRenderObjectWidget {
  const TgAnimatedTint({
    required this.progress,
    required this.from,
    required this.to,
    this.childColor,
    required super.child,
    super.key,
  });

  final Animation<double> progress;
  final Color from, to;
  final Color? childColor;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTint(progress, (from, to, childColor));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderTint).update(progress, (from, to, childColor));
}

typedef _TintColors = (Color, Color, Color?);

class _RenderTint extends RenderProxyBox {
  _RenderTint(this._progress, this._colors);

  Animation<double> _progress;
  _TintColors _colors;
  Color? _tint;

  @override
  bool get alwaysNeedsCompositing => child != null && _tint != null;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _progress.addListener(_refresh);
    _refresh();
  }

  @override
  void detach() {
    _progress.removeListener(_refresh);
    super.detach();
  }

  void update(Animation<double> progress, _TintColors colors) {
    if (_progress != progress) {
      if (attached) _progress.removeListener(_refresh);
      _progress = progress;
      if (attached) _progress.addListener(_refresh);
    }
    _colors = colors;
    _refresh();
  }

  void _refresh() {
    final (from, to, childColor) = _colors;
    final color = Color.lerp(from, to, _progress.value);
    final tint = color == childColor ? null : color;
    if (tint == _tint) return;
    final wasComposited = alwaysNeedsCompositing;
    _tint = tint;
    if (wasComposited != alwaysNeedsCompositing) {
      markNeedsCompositingBitsUpdate();
    }
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final tint = _tint;
    if (tint == null) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    layer = context.pushColorFilter(
      offset,
      ColorFilter.mode(tint, BlendMode.srcIn),
      super.paint,
      oldLayer: layer as ColorFilterLayer?,
    );
  }
}
