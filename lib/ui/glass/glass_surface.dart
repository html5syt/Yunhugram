import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'glass_sampling.dart';
import '../theme/theme.dart';

/// 可按主题取色的玻璃面。只在圆角区域内处理背后的画面，不对内容应用滤镜。
class TgGlassSurface extends StatefulWidget {
  const TgGlassSurface({
    required this.radius,
    required this.child,
    this.solid = false,
    this.rimWidth = .4,
    this.colors,
    super.key,
  });

  final double radius, rimWidth;
  final Widget child;
  final bool solid;
  final TgGlassColors? colors;

  /// 减少动态效果或启用辅助导航时，统一退回实色。
  static bool prefersSolidOf(BuildContext context) =>
      TgGlassScene.prefersSolidOf(context);

  @override
  State<TgGlassSurface> createState() => _TgGlassSurfaceState();
}

class _TgGlassSurfaceState extends State<TgGlassSurface> {
  static Future<ui.FragmentProgram>? _program;
  TgGlassColors get _colors => widget.colors ?? TgTheme.day.mainGlass;
  late _GlassRim _rim = _GlassRim(widget.radius, widget.rimWidth, _colors);

  @override
  void didUpdateWidget(covariant TgGlassSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.radius != widget.radius ||
        oldWidget.rimWidth != widget.rimWidth ||
        oldWidget.colors != widget.colors) {
      _rim = _GlassRim(widget.radius, widget.rimWidth, _colors);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sampler = widget.solid ? null : TgGlassScene.of(context);
    return CustomPaint(
      foregroundPainter: _rim,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius),
        child: FutureBuilder<ui.FragmentProgram>(
          future: sampler == null
              ? null
              : _program ??= ui.FragmentProgram.fromAsset(
                  'shaders/liquid_glass.frag',
                ),
          builder: (_, snapshot) => _GlassBackdrop(
            program: sampler == null ? null : snapshot.data,
            sampler: sampler,
            radius: widget.radius,
            colors: _colors,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _GlassBackdrop extends SingleChildRenderObjectWidget {
  const _GlassBackdrop({
    required this.program,
    required this.sampler,
    required this.radius,
    required this.colors,
    required super.child,
  });

  final ui.FragmentProgram? program;
  final TgGlassSampler? sampler;
  final double radius;
  final TgGlassColors colors;

  @override
  _RenderGlassBackdrop createRenderObject(BuildContext context) =>
      _RenderGlassBackdrop()..update(program, sampler, radius, colors);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderGlassBackdrop renderObject,
  ) => renderObject.update(program, sampler, radius, colors);
}

/// 控件内容不进入取样，也不受折射影响。
class _RenderGlassBackdrop extends RenderProxyBox {
  TgGlassSampler? _sampler;
  final _effect = LayerHandle<_GlassBackdropLayer>();
  ui.FragmentProgram? _program;
  ui.FragmentShader? _shader;
  double _radius = 0;
  TgGlassColors _colors = TgTheme.day.mainGlass;
  final _paint = Paint();

  @override
  bool get isRepaintBoundary => true;

  void update(
    ui.FragmentProgram? program,
    TgGlassSampler? sampler,
    double radius,
    TgGlassColors colors,
  ) {
    if (program == null) sampler = null;
    final changed = _sampler != sampler;
    if (changed) {
      _sampler?.forget(this);
      _effect.layer = null;
      _sampler = sampler;
    }
    if (_program != program) {
      _program = program;
      _shader?.dispose();
      _shader = program?.fragmentShader();
      _paint.shader = null;
    } else if (!changed && _radius == radius && _colors == colors) {
      return;
    }
    _radius = radius;
    _colors = colors;
    _effect.layer?.invalidate();
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) return;
    final sampler = _sampler;
    if (sampler == null) {
      _draw(context.canvas, offset, size, null);
    } else {
      final effect = _effect.layer ??= _GlassBackdropLayer(
        sample: () => sampler.sampleFor(this),
        draw: _draw,
      );
      effect.update(offset, size);
      sampler.watch(this, effect);
      context.addLayer(effect);
    }
    super.paint(context, offset);
  }

  void _draw(Canvas canvas, Offset offset, Size size, TgGlassSample? sample) {
    final shader = _shader;
    if (sample == null || shader == null) {
      _paint
        ..shader = null
        ..color = _colors.solid;
      canvas.drawRect(offset & size, _paint);
    } else {
      final density = sample.scale * 4;
      final radius = math.min(_radius, size.shortestSide / 2);
      final thickness =
          math.max(
            1,
            math.min(
              (11 * density).ceil(),
              (size.shortestSide * density / 5).floor(),
            ),
          ) /
          density;
      shader
        ..setFloat(0, sample.origin.dx)
        ..setFloat(1, sample.origin.dy)
        ..setFloat(2, sample.scale / sample.image.width)
        ..setFloat(3, sample.scale / sample.image.height)
        ..setFloat(4, size.width / 2)
        ..setFloat(5, size.height / 2)
        ..setFloat(6, radius)
        ..setFloat(7, thickness)
        ..setFloat(8, 1 / density)
        ..setFloat(9, _colors.liquidTint.r)
        ..setFloat(10, _colors.liquidTint.g)
        ..setFloat(11, _colors.liquidTint.b)
        // 普通顶栏保留原来的遮盖力度；低透明度只给底图着色。
        ..setFloat(12, math.min(.85, _colors.liquidTint.a))
        ..setImageSampler(0, sample.image, filterQuality: FilterQuality.low);
      _paint
        ..color = const Color(0xffffffff)
        ..shader = shader;
      canvas.save();
      canvas.translate(offset.dx, offset.dy);
      canvas.drawRect(Offset.zero & size, _paint);
      canvas.restore();
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    if (_effect.layer case final effect?) _sampler?.watch(this, effect);
  }

  @override
  void detach() {
    _sampler?.forget(this);
    super.detach();
  }

  @override
  void dispose() {
    _effect.layer = null;
    _shader?.dispose();
    super.dispose();
  }
}

/// 在底图之后合成玻璃，只有取样或尺寸变化才重录折射。
class _GlassBackdropLayer extends Layer {
  _GlassBackdropLayer({required this.sample, required this.draw});

  final TgGlassSample? Function() sample;
  final void Function(Canvas, Offset, Size, TgGlassSample?) draw;
  Offset _offset = Offset.zero;
  Size _size = Size.zero;
  TgGlassSample? _last;
  ui.Picture? _picture;

  @override
  bool get alwaysNeedsAddToScene => true;

  void update(Offset offset, Size size) {
    _offset = offset;
    if (_size == size) return;
    _size = size;
    invalidate();
  }

  void invalidate() {
    _picture?.dispose();
    _picture = null;
    _last = null;
  }

  @override
  void addToScene(ui.SceneBuilder builder) {
    final current = sample();
    if (_picture == null || current != _last) {
      invalidate();
      _last = current;
      final recorder = ui.PictureRecorder();
      draw(Canvas(recorder), Offset.zero, _size, current);
      _picture = recorder.endRecording();
    }
    builder.addPicture(_offset, _picture!, isComplexHint: true);
  }

  @override
  void dispose() {
    invalidate();
    super.dispose();
  }
}

/// 亮暗边来自圆角轮廓与其平移后的差集，尺寸不变时复用路径。
class _GlassRim extends CustomPainter {
  _GlassRim(this.radius, this.width, this.colors);

  final double radius, width;
  final TgGlassColors colors;
  late final _topPaint = Paint()..color = colors.rimTop;
  late final _bottomPaint = Paint()..color = colors.rimBottom;
  late final _shadowPaint = Paint()
    ..color = colors.shadow
    ..maskFilter = MaskFilter.blur(
      BlurStyle.normal,
      Shadow.convertRadiusToSigma(2.667),
    );
  Size? _size;
  late RRect _shadow;
  late Path _top, _bottom, _outside;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (_size != size) {
      _size = size;
      final rect = Offset.zero & size;
      final body = RRect.fromRectAndRadius(rect, Radius.circular(radius));
      _shadow = body.shift(const Offset(0, .85));
      final outline = Path()..addRRect(body);
      Path rim(double y) => Path.combine(
        PathOperation.difference,
        outline,
        Path()..addRRect(body.shift(Offset(0, y))),
      );
      _top = rim(width);
      _bottom = rim(-width);
      _outside = Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(rect.inflate(12))
        ..addRRect(body);
    }
    canvas.save();
    canvas.clipPath(_outside);
    canvas.drawRRect(_shadow, _shadowPaint);
    canvas.restore();
    canvas.drawPath(_top, _topPaint);
    canvas.drawPath(_bottom, _bottomPaint);
  }

  @override
  bool shouldRepaint(covariant _GlassRim oldDelegate) =>
      radius != oldDelegate.radius ||
      width != oldDelegate.width ||
      colors != oldDelegate.colors;
}
