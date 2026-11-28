import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'wallpaper.dart';
import 'wallpaper_gradient.dart';

/// 在聊天壁纸内绘制输入区渐隐，输入栏下方避开系统导航区。
class ChatInputEdge extends StatelessWidget {
  const ChatInputEdge({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => _InputFade(
    surface: ChatWallpaper.gradientOf(context)!,
    child: Padding(
      padding: EdgeInsets.only(
        top: 7,
        bottom: MediaQuery.paddingOf(context).bottom,
      ),
      child: child,
    ),
  );
}

class _InputFade extends SingleChildRenderObjectWidget {
  const _InputFade({required this.surface, required super.child});

  final WallpaperGradient surface;

  @override
  _RenderInputFade createRenderObject(BuildContext context) =>
      _RenderInputFade(surface);

  @override
  void updateRenderObject(BuildContext context, _RenderInputFade renderObject) {
    renderObject.surface = surface;
  }
}

class _RenderInputFade extends RenderProxyBox {
  _RenderInputFade(this._surface);

  WallpaperGradient _surface;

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
    _surface.paintBottomFade(context.canvas, this, offset, size);
    super.paint(context, offset);
  }
}
