import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'desktop/desktop_chat_metrics.dart';
import 'painting/desktop_text.dart';
import 'painting/text_layout.dart';
import 'theme/preferences.dart';
import 'theme/theme.dart';

/// 用同一个画布绘制聊天中的单行系统标签和圆角底色。
class TgServiceLabel extends LeafRenderObjectWidget {
  const TgServiceLabel(
    this.label, {
    this.heading = false,
    this.surface,
    this.desktopBackground,
    super.key,
  });

  final String label;
  final bool heading;
  final TgServiceLabelSurface? surface;
  final Color? desktopBackground;

  void _configure(BuildContext context, RenderServiceLabel box) {
    box.surface = surface;
    box.desktopBackground = desktopBackground;
    box.alignLeftWide = TgPreferences.of(context).alignMessagesLeftWide;
    box.configure(label, heading, (
      scale: MediaQuery.textScalerOf(context),
      direction: Directionality.of(context),
      locale: Localizations.maybeLocaleOf(context),
    ));
  }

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
  final _layout = TgServiceLabelLayout();
  late String _label;
  late bool _heading;
  late CellEnvironment _environment;
  bool _configured = false;
  TgServiceLabelSurface? _surface;
  Color? _desktopBackground;
  bool _alignLeftWide = false;

  set alignLeftWide(bool value) {
    if (_alignLeftWide == value) return;
    _alignLeftWide = value;
    markNeedsLayout();
  }

  set desktopBackground(Color? value) {
    if (_desktopBackground == value) return;
    if ((_desktopBackground == null) != (value == null)) markNeedsLayout();
    _desktopBackground = value;
    markNeedsPaint();
  }

  set surface(TgServiceLabelSurface? value) {
    if (_surface == value) return;
    _surface = value;
    markNeedsPaint();
  }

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
  void performLayout() => size = _layout.layout(
    _label,
    _environment,
    constraints,
    desktop: _desktopBackground != null,
  );

  @override
  void paint(PaintingContext context, Offset offset) => _layout.paint(
    context.canvas,
    this,
    offset,
    surface: _surface,
    desktopBackground: _desktopBackground,
  );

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
    _layout.dispose();
    super.dispose();
  }
}

/// 日期行与浮动日期共用文字排版和圆角底色。
class TgServiceLabelLayout {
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
  // 渐变未就绪时使用原版低性能模式的底色。
  static final _paint = Paint()..color = const Color(0x2d000000);
  static final _floatingPaint = Paint()..color = const Color(0x21000000);
  final _text = TgTextLayout();
  late Offset _textOffset;
  late RRect _background;
  final _fade = Paint();
  final _solid = Paint();
  static final _desktopStyle = tgDesktopText(13, Tg.background, semibold: true);
  static const desktopMarginTop = 10.0;
  static const desktopMarginBottom = 2.0;
  static const _desktopSide = 12.0;
  static const _desktopPaddingTop = 3.0;
  static const _desktopPaddingBottom = 4.0;

  Size layout(
    String label,
    CellEnvironment environment,
    BoxConstraints constraints, {
    bool desktop = false,
  }) {
    if (desktop) return _layoutDesktop(label, environment, constraints);
    _text.layout(
      label,
      _style,
      environment,
      constraints.maxWidth - _sideInset * 2,
    );
    final textHeight = _text.height.ceilToDouble();
    final size = constraints.constrain(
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
    return size;
  }

  Size _layoutDesktop(
    String label,
    CellEnvironment environment,
    BoxConstraints constraints, {
    bool alignLeftWide = false,
  }) {
    // 宽栏模式下，日期居中于左侧消息区域，而不是整个聊天栏。
    final lane =
        constraints.hasBoundedWidth &&
            alignLeftWide &&
            constraints.maxWidth >= TgDesktopChatMetrics.wideThreshold
        ? TgDesktopChatMetrics.wideLane
        : constraints.maxWidth;
    const margins = 20 + _desktopSide * 2;
    _text.layout(label, _desktopStyle, environment, lane - margins);
    final textHeight = _text.height.roundToDouble();
    final height = _desktopPaddingTop + textHeight + _desktopPaddingBottom;
    final size = constraints.constrain(
      Size(
        constraints.hasBoundedWidth
            ? constraints.maxWidth
            : _text.width + margins,
        desktopMarginTop + height + desktopMarginBottom,
      ),
    );
    final width = _text.width.roundToDouble() + _desktopSide * 2;
    final left = ((lane.isFinite ? lane : size.width) - width) ~/ 2;
    _textOffset = Offset(
      left + _desktopSide,
      desktopMarginTop + _desktopPaddingTop,
    );
    _background = RRect.fromRectAndRadius(
      Rect.fromLTWH(left.toDouble(), desktopMarginTop, width, height),
      Radius.circular((height ~/ 2).toDouble()),
    );
    return size;
  }

  void paint(
    Canvas canvas,
    RenderObject owner,
    Offset offset, {
    TgServiceLabelSurface? surface,
    Color? desktopBackground,
    double? floatingY,
    double opacity = 1,
  }) {
    final floating = floatingY != null;
    final origin = floating ? offset + Offset(0, floatingY) : offset;
    final background = _background.shift(origin);
    if (opacity < 1) {
      canvas.saveLayer(
        background.outerRect.inflate(1),
        _fade..color = Color.fromRGBO(0, 0, 0, opacity),
      );
    }
    if (desktopBackground != null) {
      canvas.drawRRect(background, _solid..color = desktopBackground);
    } else if (!(surface?.paintLabel(
          canvas,
          owner,
          offset,
          background,
          floating: floating,
        ) ??
        false)) {
      canvas.drawRRect(background, floating ? _floatingPaint : _paint);
    }
    _text.paint(canvas, origin + _textOffset);
    if (opacity < 1) canvas.restore();
  }

  void dispose() => _text.dispose();
}

/// 有壁纸时由聊天页提供底色，渐变变化时只请求重绘。
abstract interface class TgServiceLabelSurface implements Listenable {
  /// [offset] 是绘制原点，[shape] 是画布坐标。未绘制时返回 false。
  bool paintLabel(
    Canvas canvas,
    RenderObject owner,
    Offset offset,
    RRect shape, {
    required bool floating,
  });
}
