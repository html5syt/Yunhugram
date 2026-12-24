import 'dart:math' as math;

import 'package:flutter/widgets.dart';

typedef _Pose = ({double scale, Offset offset});

/// 聊天照片和相册使用同一套缩放；平移范围按照片实际显示尺寸计算。
class ChatPhotoZoom extends StatefulWidget {
  const ChatPhotoZoom({
    required this.image,
    this.onToggleControls,
    this.onZoomChanged,
    this.loading,
    this.errorBuilder,
    this.semanticLabel,
    super.key,
  });

  final ImageProvider image;
  final VoidCallback? onToggleControls;
  final ValueChanged<bool>? onZoomChanged;
  final Widget? loading;
  final ImageErrorWidgetBuilder? errorBuilder;
  final String? semanticLabel;

  @override
  State<ChatPhotoZoom> createState() => _ChatPhotoZoomState();
}

class _ChatPhotoZoomState extends State<ChatPhotoZoom>
    with SingleTickerProviderStateMixin {
  static const _rest = (scale: 1.0, offset: Offset.zero);
  static const _max = 3.0;
  final _photo = GlobalKey();
  final _pose = ValueNotifier<_Pose>(_rest);
  late final AnimationController _animation;

  @override
  void initState() {
    super.initState();
    _animation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    )..addListener(_step);
  }
  _Pose _from = _rest, _to = _rest, _start = _rest;
  Offset _focal = Offset.zero, _tap = Offset.zero;
  var _pinching = false;
  var _lastPointerCount = 0;

  Size? get _photoSize {
    final box = _photo.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize ? box.size : null;
  }

  void _set(_Pose next) {
    final wasZoomed = _pose.value.scale > 1.001;
    final isZoomed = next.scale > 1.001;
    _pose.value = next;
    if (wasZoomed != isZoomed) widget.onZoomChanged?.call(isZoomed);
  }

  _Pose _bounded(_Pose pose, Size viewport, Size photo) {
    final x = math.max(0.0, (photo.width * pose.scale - viewport.width) / 2);
    final y = math.max(0.0, (photo.height * pose.scale - viewport.height) / 2);
    return (
      scale: pose.scale,
      offset: Offset(pose.offset.dx.clamp(-x, x), pose.offset.dy.clamp(-y, y)),
    );
  }

  _Pose _at(double scale, Offset focal, _Pose start) => (
    scale: scale,
    offset: focal + (start.offset - focal) * (scale / start.scale),
  );

  void _step() {
    final t = Curves.easeOutCubic.transform(_animation.value);
    _set((
      scale: _from.scale + (_to.scale - _from.scale) * t,
      offset: Offset.lerp(_from.offset, _to.offset, t)!,
    ));
  }

  void _settle(_Pose to) {
    _animation.stop();
    if (to == _pose.value || MediaQuery.disableAnimationsOf(context)) {
      _set(to);
      return;
    }
    _from = _pose.value;
    _to = to;
    _animation.forward(from: 0);
  }

  void _doubleTap(Size viewport) {
    final photo = _photoSize;
    if (photo == null) return;
    _settle(
      _pose.value.scale == 1
          ? _bounded(
              _at(_max, _tap - viewport.center(Offset.zero), _rest),
              viewport,
              photo,
            )
          : _rest,
    );
  }

  void _update(ScaleUpdateDetails event, Size viewport) {
    final photo = _photoSize;
    if (photo == null) return;
    final currentFocal = event.localFocalPoint - viewport.center(Offset.zero);
    if (event.pointerCount > 1) {
      if (_lastPointerCount <= 1) {
        _start = _pose.value;
        _focal = currentFocal;
      }
      _pinching = true;
      final nextScale = (_start.scale * event.scale).clamp(0.25, 12.0);
      final raw = (
        scale: nextScale,
        offset:
            currentFocal +
            (_start.offset - _focal) * (nextScale / _start.scale),
      );
      _set(nextScale > 1.0 ? _bounded(raw, viewport, photo) : raw);
    } else {
      // 双指缩放松开一指时，立即以当前姿态重设锚点并无缝衔接单指拖动。
      if (_lastPointerCount > 1 || _pinching) {
        _pinching = false;
        _start = _pose.value;
        _focal = currentFocal;
      }
      if (_start.scale > 1.001) {
        _set(
          _bounded(
            (scale: _start.scale, offset: _start.offset + currentFocal - _focal),
            viewport,
            photo,
          ),
        );
      }
    }
    _lastPointerCount = event.pointerCount;
  }

  void _end(Size viewport) {
    final photo = _photoSize;
    if (photo == null) return;
    final pose = _pose.value;
    _settle(
      pose.scale <= 1
          ? _rest
          : _bounded(
              pose.scale > _max ? _at(_max, _focal, _start) : pose,
              viewport,
              photo,
            ),
    );
  }

  @override
  void dispose() {
    _animation.dispose();
    _pose.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, constraints) {
      final viewport = constraints.biggest;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onToggleControls,
        onDoubleTapDown: (details) => _tap = details.localPosition,
        onDoubleTap: () => _doubleTap(viewport),
        onScaleStart: (event) {
          _animation.stop();
          _start = _pose.value;
          _focal = event.localFocalPoint - viewport.center(Offset.zero);
          _pinching = event.pointerCount > 1;
          _lastPointerCount = event.pointerCount;
        },
        onScaleUpdate: (event) => _update(event, viewport),
        onScaleEnd: (_) {
          _pinching = false;
          _lastPointerCount = 0;
          _end(viewport);
        },
        child: ClipRect(
          child: Center(
            child: ValueListenableBuilder(
              valueListenable: _pose,
              builder: (_, pose, child) => Transform(
                transform: Matrix4.diagonal3Values(pose.scale, pose.scale, 1)
                  ..setTranslationRaw(pose.offset.dx, pose.offset.dy, 0),
                alignment: Alignment.center,
                child: child,
              ),
              child: Image(
                image: widget.image,
                fit: BoxFit.contain,
                semanticLabel: widget.semanticLabel,
                errorBuilder: widget.errorBuilder,
                frameBuilder: (_, child, frame, sync) => frame != null || sync
                    ? RepaintBoundary(key: _photo, child: child)
                    : widget.loading ?? const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      );
    },
  );
}
