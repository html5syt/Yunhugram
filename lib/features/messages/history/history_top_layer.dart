import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../../ui/painting/text_layout.dart';
import '../../../ui/service_label.dart';
import '../wallpaper/wallpaper_edge_fade.dart';
import '../wallpaper/wallpaper_gradient.dart';

typedef HistoryDatePlacement = ({double shift, bool replacesRow});

/// 历史列表决定日期和位置，固定绘制层只读取排版结果。
class HistoryFloatingDate extends ValueNotifier<HistoryDatePlacement?> {
  HistoryFloatingDate() : super(null);

  final _label = TgServiceLabelLayout();
  DateTime? topDay;

  double layout(
    String text,
    CellEnvironment environment,
    double width, {
    required bool desktop,
  }) {
    final height = _label
        .layout(
          text,
          environment,
          BoxConstraints.tightFor(width: width),
          desktop: desktop,
        )
        .height;
    // 跨日时位置可能不变，但文字已换成另一天。
    notifyListeners();
    return height;
  }

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }
}

/// 在历史之后、顶栏之前绘制渐隐和浮动日期，不改变列表的触摸范围。
class HistoryTopLayer extends SingleChildRenderObjectWidget {
  const HistoryTopLayer({
    required this.date,
    required this.opacity,
    required this.surface,
    required this.topObstruction,
    this.desktopDateBackground,
    required super.child,
    super.key,
  });

  final HistoryFloatingDate? date;
  final Animation<double> opacity;
  final WallpaperGradient? surface;
  final double topObstruction;
  final Color? desktopDateBackground;

  @override
  RenderHistoryTopLayer createRenderObject(BuildContext context) =>
      RenderHistoryTopLayer()..configure(
        date,
        opacity,
        surface,
        topObstruction,
        desktopDateBackground,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderHistoryTopLayer renderObject,
  ) => renderObject.configure(
    date,
    opacity,
    surface,
    topObstruction,
    desktopDateBackground,
  );
}

class RenderHistoryTopLayer extends RenderProxyBox {
  HistoryFloatingDate? _date;
  Animation<double>? _opacity;
  WallpaperGradient? _surface;
  double _topObstruction = 0;
  Color? _desktopDateBackground;
  Listenable? _repaint;

  void configure(
    HistoryFloatingDate? date,
    Animation<double> opacity,
    WallpaperGradient? surface,
    double topObstruction,
    Color? desktopDateBackground,
  ) {
    if (_date != date || _opacity != opacity || _surface != surface) {
      if (attached) _repaint?.removeListener(markNeedsPaint);
      _date = date;
      _opacity = opacity;
      _surface = surface;
      _repaint = Listenable.merge([date, if (date != null) opacity, surface]);
      if (attached) _repaint?.addListener(markNeedsPaint);
      markNeedsPaint();
    }
    if (_topObstruction != topObstruction ||
        _desktopDateBackground != desktopDateBackground) {
      _desktopDateBackground = desktopDateBackground;
      _topObstruction = topObstruction;
      markNeedsPaint();
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _repaint?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _repaint?.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    final surface = _surface;
    if (_topObstruction > 0 && surface != null) {
      surface.paintEdgeFade(
        context.canvas,
        this,
        offset,
        Size(size.width, (_topObstruction + 1).clamp(0, size.height)),
        WallpaperFadeEdge.top,
      );
    }
    final date = _date;
    if (date == null || _topObstruction >= size.height) return;
    final placement = date.value;
    if (placement == null) return;
    final opacity = placement.replacesRow ? 1.0 : _opacity!.value;
    if (opacity == 0) return;

    final canvas = context.canvas;
    if (placement.shift < 0) {
      canvas.save();
      canvas.clipRect(
        Rect.fromLTRB(
          offset.dx,
          offset.dy + _topObstruction,
          offset.dx + size.width,
          offset.dy + size.height,
        ),
        doAntiAlias: false,
      );
    }
    // 暂无按日期定位的历史接口，浮动日期只显示，不响应点击。
    date._label.paint(
      canvas,
      this,
      offset,
      surface: surface,
      floatingY: _topObstruction + placement.shift,
      desktopBackground: _desktopDateBackground,
      opacity: opacity,
    );
    if (placement.shift < 0) canvas.restore();
  }
}
