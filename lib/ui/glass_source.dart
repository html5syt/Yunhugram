part of 'glass_sampling.dart';

/// 封装壁纸或页面底图。兄弟层的渐隐和玻璃不在取样范围内。
class TgGlassBoxSource extends SingleChildRenderObjectWidget {
  const TgGlassBoxSource({required super.child, super.key});

  @override
  RenderProxyBox createRenderObject(BuildContext context) =>
      _RenderGlassBoxSource()..sampler = TgGlassScene.of(context);

  @override
  void updateRenderObject(BuildContext context, RenderProxyBox renderObject) {
    (renderObject as _RenderGlassBoxSource).sampler = TgGlassScene.of(context);
  }
}

/// 单独保留普通消息的图层，不改变倒序列表的位置和绘制顺序。
class TgGlassSliverSource extends SingleChildRenderObjectWidget {
  const TgGlassSliverSource({required Widget sliver, super.key})
    : super(child: sliver);

  @override
  RenderProxySliver createRenderObject(BuildContext context) =>
      _RenderGlassSliverSource()..sampler = TgGlassScene.of(context);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderProxySliver renderObject,
  ) {
    (renderObject as _RenderGlassSliverSource).sampler = TgGlassScene.of(
      context,
    );
  }
}

class _RenderGlassBoxSource extends RenderProxyBox with _GlassSourceRender {
  @override
  void register(TgGlassSampler sampler) => sampler._base = this;

  @override
  void unregister(TgGlassSampler sampler) {
    if (identical(sampler._base, this)) sampler._base = null;
  }
}

class _RenderGlassSliverSource extends RenderProxySliver
    with _GlassSourceRender {
  @override
  void register(TgGlassSampler sampler) => sampler._slivers.add(this);

  @override
  void unregister(TgGlassSampler sampler) => sampler._slivers.remove(this);

  _Source? sourceRelativeTo(RenderBox base) {
    final retained = sourceLayer;
    final viewport = retained == null
        ? null
        : RenderAbstractViewport.maybeOf(this);
    if (retained == null || viewport == null) return null;
    final at = MatrixUtils.getAsTranslation(getTransformTo(base));
    if (at == null || !at.isFinite) return null;
    return (
      layer: retained,
      revision: retained.revision,
      at: at,
      clip: MatrixUtils.transformRect(
        viewport.getTransformTo(base),
        viewport.paintBounds,
      ),
    );
  }
}

mixin _GlassSourceRender on RenderObject {
  TgGlassSampler? _sampler;
  @override
  bool get isRepaintBoundary => true;

  set sampler(TgGlassSampler? value) {
    if (identical(_sampler, value)) return;
    final previous = _sampler;
    if (attached && previous != null) unregister(previous);
    _sampler = value;
    if (attached && value != null) register(value);
  }

  _GlassSourceLayer? get sourceLayer {
    final source = layer as _GlassSourceLayer?;
    return source != null && source.attached && source.revision != 0
        ? source
        : null;
  }

  void register(TgGlassSampler sampler);
  void unregister(TgGlassSampler sampler);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    if (_sampler case final sampler?) register(sampler);
  }

  @override
  void detach() {
    if (_sampler case final sampler?) unregister(sampler);
    super.detach();
  }

  @override
  OffsetLayer updateCompositedLayer({
    required covariant _GlassSourceLayer? oldLayer,
  }) => oldLayer ?? _GlassSourceLayer();
}

class _GlassSourceLayer extends OffsetLayer {
  int revision = 0;

  @override
  void addToScene(ui.SceneBuilder builder) {
    super.addToScene(builder);
    revision++;
  }

  /// 取样复用引擎图层，不触发这棵图层树再次合成。
  void replay(ui.SceneBuilder builder, Offset at) {
    final translation = at - offset;
    builder.pushOffset(translation.dx, translation.dy);
    builder.addRetained(engineLayer!);
    builder.pop();
  }
}
