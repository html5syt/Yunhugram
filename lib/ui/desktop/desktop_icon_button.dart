import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../painting/cell_image.dart';
import '../controls/row_interaction.dart';

/// 桌面图标按钮。显隐、悬停和按下效果只在绘制阶段更新。
class TgDesktopIconButton extends StatefulWidget {
  const TgDesktopIconButton({
    required this.label,
    required this.onTap,
    required this.icon,
    required this.iconBounds,
    required this.pressBounds,
    required this.color,
    required this.hoverColor,
    required this.pressColor,
    this.visible = true,
    super.key,
  });

  final String label;
  final VoidCallback? onTap;
  final bool visible;
  final AssetImage icon;
  final Rect iconBounds, pressBounds;
  final Color color, hoverColor, pressColor;

  @override
  State<TgDesktopIconButton> createState() => _TgDesktopIconButtonState();
}

class _TgDesktopIconButtonState extends State<TgDesktopIconButton>
    with TickerProviderStateMixin {
  final _hovered = ValueNotifier(false);
  final _highlighted = ValueNotifier(false);
  final _origin = ValueNotifier<Offset?>(null);
  late final _spread = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );
  late final _fade =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 200),
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _spread.stop();
          _origin.value = null;
        }
      });
  late final _visibility = AnimationController(
    vsync: this,
    value: widget.visible ? 1 : 0,
    duration: const Duration(milliseconds: 120),
  );
  int? _pointer;
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) {
      _visibility.value = widget.visible ? 1 : 0;
      _spread.value = 1;
      _fade.value = _pointer == null ? 1 : 0;
    }
  }

  @override
  void didUpdateWidget(TgDesktopIconButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible == oldWidget.visible) return;
    final target = widget.visible ? 1.0 : 0.0;
    if (_reduceMotion) {
      _visibility.value = target;
    } else {
      _visibility.animateTo(target);
    }
  }

  void _down(PointerDownEvent event) {
    if (!widget.visible ||
        widget.onTap == null ||
        _pointer != null ||
        event.buttons != kPrimaryButton) {
      return;
    }
    final point = event.localPosition;
    final rect = Directionality.of(context) == TextDirection.rtl
        ? _mirror(widget.pressBounds, context.size!.width)
        : widget.pressBounds;
    if (!rect.contains(point)) return;
    _pointer = event.pointer;
    _origin.value = point;
    _fade.value = 0;
    if (_reduceMotion) {
      _spread.value = 1;
    } else {
      _spread.forward(from: 0);
    }
  }

  void _release(PointerEvent event) {
    if (_pointer != event.pointer) return;
    _pointer = null;
    if (_reduceMotion) {
      _fade.value = 1;
    } else {
      _fade.forward();
    }
  }

  @override
  void dispose() {
    _hovered.dispose();
    _highlighted.dispose();
    _origin.dispose();
    _visibility.dispose();
    _spread.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    excluding: !widget.visible,
    child: MouseRegion(
      onEnter: (_) => _hovered.value = true,
      onExit: (_) => _hovered.value = false,
      child: Listener(
        onPointerDown: _down,
        onPointerUp: _release,
        onPointerCancel: _release,
        child: TgRowInteraction(
          label: widget.label,
          onTap: widget.visible ? widget.onTap : null,
          highlight: _highlighted,
          child: _IconSurface(this),
        ),
      ),
    ),
  );
}

Rect _mirror(Rect rect, double width) =>
    rect.translate(width - rect.right - rect.left, 0);

class _IconSurface extends LeafRenderObjectWidget {
  const _IconSurface(this.state);

  final _TgDesktopIconButtonState state;

  @override
  _IconBox createRenderObject(BuildContext context) =>
      _IconBox(state)..configure(context);

  @override
  void updateRenderObject(BuildContext context, _IconBox renderObject) =>
      renderObject.configure(context);
}

class _IconBox extends RenderBox {
  _IconBox(this._state);

  final _TgDesktopIconButtonState _state;
  late final _changes = Listenable.merge([
    _state._hovered,
    _state._highlighted,
    _state._origin,
    _state._spread,
    _state._fade,
    _state._visibility,
  ]);
  final _paint = Paint();
  late final _image = TgCellImage(markNeedsPaint);
  late ImageConfiguration _configuration;
  TgDesktopIconButton get _button => _state.widget;
  late TextDirection _direction;

  void configure(BuildContext context) {
    _direction = Directionality.of(context);
    _configuration = createLocalImageConfiguration(context);
    if (attached) _bind();
    markNeedsPaint();
  }

  void _bind() => _image.bind(_button.icon, _configuration);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _changes.addListener(markNeedsPaint);
    _bind();
  }

  @override
  void detach() {
    _changes.removeListener(markNeedsPaint);
    _image.unbind();
    super.detach();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() => size = computeDryLayout(constraints);

  @override
  bool get isRepaintBoundary => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    final visibility = _state._visibility.value;
    if (visibility <= 0) return;
    final canvas = context.canvas;
    final rtl = _direction == TextDirection.rtl;
    Rect bounds(Rect rect) => rtl ? _mirror(rect, size.width) : rect;
    final origin = _state._origin.value;
    final opacity = (1 - _state._fade.value) * visibility;
    if (origin != null && opacity > 0) {
      final mask = bounds(_button.pressBounds);
      final dx = math.max(origin.dx - mask.left, mask.right - origin.dx);
      final dy = math.max(origin.dy - mask.top, mask.bottom - origin.dy);
      final extent = Offset(dx, dy).distance.round();
      final t = 1 - _state._spread.value;
      final radius = (extent * (1 - t * t * t * t * t)).roundToDouble();
      _paint.color = _button.pressColor.withValues(
        alpha: _button.pressColor.a * opacity,
      );
      if (radius == extent) {
        canvas.drawOval(mask.shift(offset), _paint);
      } else if (radius > 0) {
        // 将按下波纹限制在原版的圆形范围内，不另存绘制内容。
        canvas.save();
        canvas.clipRRect(
          RRect.fromRectAndRadius(
            mask.shift(offset),
            Radius.circular(mask.shortestSide / 2),
          ),
        );
        canvas.drawCircle(offset + origin, radius, _paint);
        canvas.restore();
      }
    }
    final color =
        _state._hovered.value ||
            _state._highlighted.value ||
            _state._pointer != null
        ? _button.hoverColor
        : _button.color;
    final icon = bounds(_button.iconBounds).shift(offset);
    _image.paint(
      canvas,
      visibility == 1
          ? icon
          : Rect.fromCenter(
              center: icon.center,
              width: icon.width * visibility,
              height: icon.height * visibility,
            ),
      tint: visibility == 1
          ? color
          : color.withValues(alpha: color.a * visibility),
    );
  }
}
