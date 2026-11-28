import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'theme.dart';

// 原版磨砂半径为 40dp。Flutter 的模糊滤镜接收标准差。
final _frostSigma = Shadow.convertRadiusToSigma(40);
final _blur = ui.ImageFilter.blur(
  sigmaX: _frostSigma,
  sigmaY: _frostSigma,
  tileMode: TileMode.clamp,
);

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
      MediaQuery.disableAnimationsOf(context) ||
      MediaQuery.accessibleNavigationOf(context);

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
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: _rim,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: FutureBuilder<ui.FragmentProgram>(
        future: !widget.solid && ui.ImageFilter.isShaderFilterSupported
            ? _program ??= ui.FragmentProgram.fromAsset(
                'shaders/liquid_glass.frag',
              )
            : null,
        builder: (_, snapshot) => _GlassBackdrop(
          program: snapshot.data,
          radius: widget.radius,
          solid: widget.solid,
          colors: _colors,
          child: widget.child,
        ),
      ),
    ),
  );
}

class _GlassBackdrop extends SingleChildRenderObjectWidget {
  const _GlassBackdrop({
    required this.program,
    required this.radius,
    required this.solid,
    required this.colors,
    required super.child,
  });

  final ui.FragmentProgram? program;
  final double radius;
  final bool solid;
  final TgGlassColors colors;

  @override
  _RenderGlassBackdrop createRenderObject(BuildContext context) =>
      _RenderGlassBackdrop(program, radius, solid, colors);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderGlassBackdrop renderObject,
  ) {
    renderObject.update(program, radius, solid, colors);
  }
}

/// 使用绘制后端的背板纹理，不把列表转成图片。
class _RenderGlassBackdrop extends RenderProxyBox {
  _RenderGlassBackdrop(this._program, this._radius, this._solid, this._colors);

  ui.FragmentProgram? _program;
  double _radius;
  bool _solid;
  TgGlassColors _colors;
  ui.FragmentShader? _shader;
  ui.ImageFilter? _filter;
  (Size, Rect, double, double)? _geometry;
  final Paint _tint = Paint();

  @override
  bool get alwaysNeedsCompositing => !_solid && child != null;

  void update(
    ui.FragmentProgram? program,
    double radius,
    bool solid,
    TgGlassColors colors,
  ) {
    if (_program == program &&
        _radius == radius &&
        _solid == solid &&
        _colors == colors) {
      return;
    }
    if (_program != program || _radius != radius || _colors != colors) {
      _geometry = null;
    }
    _colors = colors;
    _program = program;
    _radius = radius;
    if (_solid != solid) {
      _solid = solid;
      markNeedsCompositingBitsUpdate();
    }
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty || child == null) {
      layer = null;
      return;
    }
    if (_solid) {
      layer = null;
      _tint.color = _colors.solid;
      _paintTinted(context, offset);
      return;
    }

    final liquid = _resolveLiquid();
    layer ??= BackdropFilterLayer();
    final backdrop = layer! as BackdropFilterLayer;
    backdrop.filter = liquid ?? _blur;
    _tint.color = _colors.frostTint;
    context.pushLayer(
      backdrop,
      liquid == null ? _paintTinted : super.paint,
      offset,
    );
  }

  ui.ImageFilter? _resolveLiquid() {
    final program = _program;
    final root = owner?.rootNode;
    if (program == null || root is! RenderView) return null;
    // 先取窗口逻辑坐标，再换算为背板纹素坐标。
    final position = MatrixUtils.getAsTranslation(getTransformTo(null));
    if (position == null) return null;

    final density = root.configuration.devicePixelRatio;
    final viewport = root.configuration.toPhysicalSize(root.size);
    final rect = (position * density) & (size * density);
    final radius = math.min(_radius * density, rect.shortestSide / 2);
    // 玻璃厚度按物理像素取整，和 `BlurredBackgroundDrawable` 一致。
    final thickness = math
        .max(
          1,
          math.min((11 * density).ceil(), (rect.shortestSide / 5).floor()),
        )
        .toDouble();
    final geometry = (viewport, rect, radius, thickness);
    if (_geometry != geometry) {
      _geometry = geometry;
      _shader?.dispose();
      final shader = _shader = program.fragmentShader();
      // 前两个值由绘制后端填写，其余值只在几何位置或配色变化时更新。
      shader
        ..setFloat(2, viewport.width)
        ..setFloat(3, viewport.height)
        ..setFloat(4, rect.center.dx)
        ..setFloat(5, rect.center.dy)
        ..setFloat(6, rect.width / 2)
        ..setFloat(7, rect.height / 2)
        ..setFloat(8, radius)
        ..setFloat(9, thickness)
        ..setFloat(10, _colors.frostTint.r)
        ..setFloat(11, _colors.frostTint.g)
        ..setFloat(12, _colors.frostTint.b)
        ..setFloat(13, _colors.liquidTint.r)
        ..setFloat(14, _colors.liquidTint.g)
        ..setFloat(15, _colors.liquidTint.b);
      _filter = ui.ImageFilter.shader(shader);
    }
    return _filter;
  }

  void _paintTinted(PaintingContext context, Offset offset) {
    context.canvas.drawRect(offset & size, _tint);
    super.paint(context, offset);
  }

  @override
  void dispose() {
    _shader?.dispose();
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
