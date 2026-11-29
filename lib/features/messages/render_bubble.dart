import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import '../../ui/painting/text_layout.dart';
import '../../ui/theme.dart';
import 'bubble_layout.dart';
import 'desktop_bubble_tail.dart';
import 'wallpaper_gradient.dart';

/// 测量和绘制使用同一份布局结果。最后一行放不下时间时才另起一行。
class RenderMessageBubble extends RenderBox {
  BubbleData? _data;
  late CellEnvironment _env;
  final _body = TgTextLayout(singleLine: false),
      _sender = TgTextLayout(),
      _time = TgTextLayout(),
      _role = TgTextLayout();
  TapGestureRecognizer? _roleTap;
  VoidCallback? _openRole;
  final _paint = Paint();
  TgBubbleColors? _colors;
  late Color _senderColor, _dimmedColor;
  WallpaperGradient? _surface;
  BubbleLayout? _layout;
  bool _desktop = false;
  DesktopBubbleTail? _tail;
  Color? _shadow;
  double? _width;

  // 固定配色可缓存整行。共享渐变随滚动位置取色，不能缓存整行。
  @override
  bool get isRepaintBoundary => _surface == null;

  void configureColors(
    TgBubbleColors colors, {
    required Color sender,
    required Color dimmed,
    WallpaperGradient? surface,
    Color? shadow,
  }) {
    if (_colors == colors &&
        _senderColor == sender &&
        _dimmedColor == dimmed &&
        _surface == surface &&
        _shadow == shadow) {
      return;
    }
    final wasBoundary = isRepaintBoundary;
    _colors = colors;
    _senderColor = sender;
    _dimmedColor = dimmed;
    _surface = surface;
    _shadow = shadow;
    if (wasBoundary != isRepaintBoundary) markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  void configureRole(VoidCallback? onTap) {
    if ((_openRole == null) != (onTap == null)) markNeedsSemanticsUpdate();
    _openRole = onTap;
  }

  void configure(
    BubbleData data,
    CellEnvironment env, {
    required bool desktop,
    DesktopBubbleTail? tail,
  }) {
    if (_tail != tail) {
      if (attached) _tail?.removeListener(markNeedsPaint);
      _tail = tail;
      if (attached) _tail?.addListener(markNeedsPaint);
      markNeedsPaint();
    }
    if (_data == data && _env == env && _desktop == desktop) return;
    _desktop = desktop;
    _data = data;
    _env = env;
    _layout = null;
    markNeedsLayout();
    markNeedsSemanticsUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _tail?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _tail?.removeListener(markNeedsPaint);
    super.detach();
  }

  BubbleLayout _measure(
    double width,
    TgTextLayout body,
    TgTextLayout sender,
    TgTextLayout time,
    TgTextLayout role,
  ) => (_desktop ? measureDesktopBubble : measureAndroidBubble)(
    _data!,
    _env,
    width,
    body,
    sender,
    time,
    role,
  );

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final width = constraints.maxWidth;
    if (_width == width && _layout != null) {
      return constraints.constrain(Size(width, _layout!.height));
    }
    final body = TgTextLayout(singleLine: false);
    final sender = TgTextLayout();
    final time = TgTextLayout();
    final role = TgTextLayout();
    try {
      return constraints.constrain(
        Size(width, _measure(width, body, sender, time, role).height),
      );
    } finally {
      body.dispose();
      sender.dispose();
      time.dispose();
      role.dispose();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    if (_width != width || _layout == null) {
      _layout = _measure(width, _body, _sender, _time, _role);
      _width = width;
    }
    size = constraints.constrain(Size(width, _layout!.height));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas, layout = _layout!, data = _data!;
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.clipRect(Offset.zero & size);
    final colors = _colors!;
    if (layout.desktop case final outline?) {
      paintDesktopBubble(
        canvas,
        outline,
        _paint,
        fill: colors.fill,
        shadow: _shadow!,
        tail: _tail,
        right: layout.right,
        joinedBelow: data.joinBelow,
      );
    } else if (_surface case final surface?) {
      surface.paintBubble(canvas, this, layout.android!, colors.gradient!);
    } else {
      canvas.drawPath(layout.android!, _paint..color = colors.fill);
    }
    if (data.sender.isNotEmpty) {
      _sender.paint(canvas, layout.sender, color: _senderColor);
    }
    if (layout.role case final role?) {
      _role.paint(canvas, role.topLeft, color: _dimmedColor);
    }
    _body.paint(
      canvas,
      layout.text,
      color: data.dimmed ? _dimmedColor : colors.text,
    );
    _time.paint(canvas, layout.time, color: colors.time);
    canvas.restore();
  }

  @override
  bool hitTestSelf(Offset position) =>
      _openRole != null &&
      (_layout?.role?.inflate(6).contains(position) ?? false);

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is PointerDownEvent) {
      (_roleTap ??= TapGestureRecognizer()..onTap = _activateRole).addPointer(
        event,
      );
    }
  }

  void _activateRole() => _openRole?.call();

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    final data = _data!;
    config.isSemanticBoundary = true;
    config.textDirection = _env.direction;
    if (_layout?.role != null && _openRole != null) {
      config.onTap = _activateRole;
    }
    config.label = [
      if (data.sender.isNotEmpty) data.sender,
      if (_layout?.role != null) data.role,
      data.body,
      data.time,
    ].join(', ');
  }

  @override
  void dispose() {
    _roleTap?.dispose();
    _role.dispose();
    _sender.dispose();
    _body.dispose();
    _time.dispose();
    super.dispose();
  }
}
