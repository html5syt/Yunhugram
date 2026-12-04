import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'wallpaper.dart';
import 'wallpaper_edge_fade.dart';
import 'wallpaper_gradient.dart';

/// 在控件后方直接绘制对应的壁纸渐隐，不改动布局或触摸范围。
class ChatWallpaperEdge extends StatelessWidget {
  const ChatWallpaperEdge({required this.edge, required this.child, super.key});

  final WallpaperFadeEdge edge;
  final Widget child;

  @override
  Widget build(BuildContext context) => _WallpaperEdge(
    surface: ChatWallpaper.gradientOf(context)!,
    edge: edge,
    child: child,
  );
}

class _WallpaperEdge extends SingleChildRenderObjectWidget {
  const _WallpaperEdge({
    required this.surface,
    required this.edge,
    required super.child,
  });

  final WallpaperGradient surface;
  final WallpaperFadeEdge edge;

  @override
  _RenderWallpaperEdge createRenderObject(BuildContext context) =>
      _RenderWallpaperEdge(surface, edge);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderWallpaperEdge renderObject,
  ) {
    renderObject
      ..surface = surface
      ..edge = edge;
  }
}

class _RenderWallpaperEdge extends RenderProxyBox {
  _RenderWallpaperEdge(this._surface, this._edge);

  WallpaperGradient _surface;
  WallpaperFadeEdge _edge;

  set edge(WallpaperFadeEdge value) {
    if (_edge == value) return;
    _edge = value;
    markNeedsPaint();
  }

  set surface(WallpaperGradient value) {
    if (_surface == value) return;
    if (attached) _surface.removeListener(markNeedsPaint);
    _surface = value;
    if (attached) _surface.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _surface.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _surface.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    _surface.paintEdgeFade(context.canvas, this, offset, size, _edge);
    super.paint(context, offset);
  }
}
