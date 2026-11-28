import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

part 'glass_source.dart';

/// 同一页面的玻璃共用取样。底图与列表必须排在玻璃之前合成。
class TgGlassScene extends StatefulWidget {
  const TgGlassScene({required this.child, super.key});

  final Widget child;

  static TgGlassSampler? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_GlassScope>()?.sampler;

  /// 无障碍设置关闭动态取样，玻璃改用同主题的实色。
  static bool prefersSolidOf(BuildContext context) =>
      (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ||
      (MediaQuery.maybeAccessibleNavigationOf(context) ?? false);

  @override
  State<TgGlassScene> createState() => _TgGlassSceneState();
}

class _TgGlassSceneState extends State<TgGlassScene> {
  final _sampler = TgGlassSampler._();

  @override
  Widget build(BuildContext context) => _GlassScope(
    sampler: TgGlassScene.prefersSolidOf(context) ? null : _sampler,
    child: _GlassSceneLayerHost(sampler: _sampler, child: widget.child),
  );

  @override
  void dispose() {
    _sampler._dispose();
    super.dispose();
  }
}

class _GlassSceneLayerHost extends SingleChildRenderObjectWidget {
  const _GlassSceneLayerHost({required this.sampler, required super.child});

  final TgGlassSampler sampler;

  @override
  RenderProxyBox createRenderObject(BuildContext context) =>
      _RenderGlassScene(sampler);
}

class _RenderGlassScene extends RenderProxyBox {
  _RenderGlassScene(this.sampler);

  final TgGlassSampler sampler;

  @override
  bool get isRepaintBoundary => true;

  @override
  OffsetLayer updateCompositedLayer({required OffsetLayer? oldLayer}) =>
      oldLayer ?? _GlassSceneLayer(sampler);
}

class _GlassSceneLayer extends OffsetLayer {
  _GlassSceneLayer(this.sampler);

  final TgGlassSampler sampler;

  @override
  void addToScene(ui.SceneBuilder builder) {
    sampler._prepared = false;
    super.addToScene(builder);
  }
}

class _GlassScope extends InheritedWidget {
  const _GlassScope({required this.sampler, required super.child});

  final TgGlassSampler? sampler;

  @override
  bool updateShouldNotify(_GlassScope oldWidget) =>
      sampler != oldWidget.sampler;
}

typedef TgGlassSample = ({ui.Image image, Offset origin, double scale});
typedef _Source = ({
  _GlassSourceLayer layer,
  int revision,
  Offset at,
  Rect clip,
});

/// 合成玻璃时从已有图层取样，不重新布局或在 Dart 读取像素。
class TgGlassSampler {
  TgGlassSampler._();

  static const _grid = 16.0, _padding = 12.0;
  static final _blurSigma = Shadow.convertRadiusToSigma(6);
  static final _blur = ui.ImageFilter.blur(
    sigmaX: _blurSigma,
    sigmaY: _blurSigma,
    tileMode: TileMode.clamp,
  );
  // 以亮度权重将原始画面的饱和度提高到三倍。
  static const _saturation = ui.ColorFilter.matrix(<double>[
    2.5748,
    -1.4304,
    -.1444,
    0,
    0,
    -.4252,
    1.5696,
    -.1444,
    0,
    0,
    -.4252,
    -1.4304,
    2.8556,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ]);

  _RenderGlassBoxSource? _base;
  final _slivers = <_RenderGlassSliverSource>{};
  final _requests = <RenderBox, Layer>{};
  final _samples = <RenderBox, TgGlassSample>{};
  var _cache = <Rect, _GlassImage>{};
  bool _prepared = false;

  void watch(RenderBox box, Layer layer) => _requests[box] = layer;

  void forget(RenderBox box) {
    _requests.remove(box);
    _samples.remove(box);
    if (_requests.isEmpty) _clearCache();
  }

  /// 先合成底图和列表，再为同一页的玻璃一次取样。
  TgGlassSample? sampleFor(RenderBox box) {
    if (!_prepared) {
      _prepared = true;
      _refresh();
    }
    return _samples[box];
  }

  void _refresh() {
    _samples.clear();
    final base = _base;
    final baseLayer = base?.sourceLayer;
    final fresh = <Rect, _GlassImage>{};
    if (_requests.isNotEmpty && base != null && baseLayer != null) {
      final bounds = Offset.zero & base.size;
      final owner = base.owner?.rootNode;
      final density = owner is RenderView
          ? owner.configuration.devicePixelRatio
          : 1.0;
      final parts = <_Source>[
        (
          layer: baseLayer,
          revision: baseLayer.revision,
          at: Offset.zero,
          clip: bounds,
        ),
        for (final sliver in _slivers) ?sliver.sourceRelativeTo(base),
      ];
      final regions = <_GlassRegion>[];
      for (final entry in _requests.entries) {
        if (!entry.value.attached) continue;
        final box = entry.key;
        final at = box.attached && box.hasSize
            ? MatrixUtils.getAsTranslation(box.getTransformTo(base))
            : null;
        final region = at == null
            ? Rect.zero
            : _aligned((at & box.size).inflate(_padding)).intersect(bounds);
        if (at == null || region.isEmpty || !region.isFinite) continue;
        // 相邻玻璃共用同一张纹理，远离的顶栏和输入栏各自取样。
        final group = _GlassRegion(region, [(box, at)]);
        for (var i = regions.length - 1; i >= 0; i--) {
          if (regions[i].bounds.overlaps(group.bounds)) {
            final previous = regions.removeAt(i);
            group.bounds = group.bounds.expandToInclude(previous.bounds);
            group.requests.addAll(previous.requests);
          }
        }
        regions.add(group);
      }
      for (final region in regions) {
        final rect = region.bounds;
        final sources = [
          for (final part in parts)
            if (part.clip.overlaps(rect)) part,
        ];
        final scale = density / 4;
        final old = _cache[rect];
        final current = fresh[rect] =
            old != null &&
                old.scale == scale &&
                listEquals(old.sources, sources)
            ? old
            : _GlassImage(_capture(rect, scale, sources), scale, sources);
        for (final (box, at) in region.requests) {
          _samples[box] = (
            image: current.image,
            origin: at - rect.topLeft,
            scale: scale,
          );
        }
      }
    }
    for (final entry in _cache.entries) {
      if (!identical(entry.value, fresh[entry.key])) {
        entry.value.image.dispose();
      }
    }
    _cache = fresh;
  }

  /// 保留原合成图层，只把需要的区域渲染到低分辨率图像。
  ui.Image _capture(Rect rect, double scale, List<_Source> sources) {
    final transform = Matrix4.diagonal3Values(scale, scale, 1)
      ..translateByDouble(-rect.left, -rect.top, 0, 1);
    final builder = ui.SceneBuilder()
      ..pushTransform(transform.storage)
      ..pushColorFilter(_saturation)
      ..pushImageFilter(_blur);
    for (final part in sources) {
      builder.pushClipRect(part.clip.intersect(rect));
      part.layer.replay(builder, part.at);
      builder.pop();
    }
    final scene = builder.build();
    try {
      return scene.toImageSync(
        (rect.width * scale).ceil(),
        (rect.height * scale).ceil(),
      );
    } finally {
      scene.dispose();
    }
  }

  static Rect _aligned(Rect rect) => Rect.fromLTRB(
    (rect.left / _grid).floorToDouble() * _grid,
    (rect.top / _grid).floorToDouble() * _grid,
    (rect.right / _grid).ceilToDouble() * _grid,
    (rect.bottom / _grid).ceilToDouble() * _grid,
  );

  void _dispose() {
    _requests.clear();
    _samples.clear();
    _clearCache();
  }

  void _clearCache() {
    for (final entry in _cache.values) {
      entry.image.dispose();
    }
    _cache.clear();
  }
}

class _GlassRegion {
  _GlassRegion(this.bounds, this.requests);

  Rect bounds;
  final List<(RenderBox, Offset)> requests;
}

class _GlassImage {
  _GlassImage(this.image, this.scale, this.sources);

  final ui.Image image;
  final double scale;
  final List<_Source> sources;
}
