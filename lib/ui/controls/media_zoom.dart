import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

typedef _ZoomPose = ({double scale, Offset offset});

/// 复刻 Telegram 媒体查看器的平滑自由缩放容器（支持双指捏合、滚轮缩放、双击放大/还原与放大后拖拽平移），
/// 供视频查看器与全屏摄像头/共享画面共用。
class TgMediaZoom extends StatefulWidget {
  const TgMediaZoom({
    required this.child,
    this.maxScale = 5.0,
    this.doubleTapScale = 2.5,
    this.onTap,
    this.onZoomChanged,
    super.key,
  });

  final Widget child;
  final double maxScale;
  final double doubleTapScale;
  final VoidCallback? onTap;
  final ValueChanged<bool>? onZoomChanged;

  @override
  State<TgMediaZoom> createState() => _TgMediaZoomState();
}

class _TgMediaZoomState extends State<TgMediaZoom>
    with SingleTickerProviderStateMixin {
  static const _rest = (scale: 1.0, offset: Offset.zero);
  final _pose = ValueNotifier<_ZoomPose>(_rest);
  late final AnimationController _anim;

  _ZoomPose _from = _rest, _to = _rest, _start = _rest;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(_step);
  }
  Offset _focal = Offset.zero, _tap = Offset.zero;
  bool _pinching = false;

  void _set(_ZoomPose next) {
    final wasZoomed = _pose.value.scale > 1.01;
    final nowZoomed = next.scale > 1.01;
    _pose.value = next;
    if (wasZoomed != nowZoomed) {
      widget.onZoomChanged?.call(nowZoomed);
    }
  }

  _ZoomPose _bounded(_ZoomPose pose, Size viewport) {
    if (pose.scale <= 1.0) return _rest;
    final maxX = math.max(0.0, (viewport.width * (pose.scale - 1)) / 2);
    final maxY = math.max(0.0, (viewport.height * (pose.scale - 1)) / 2);
    return (
      scale: pose.scale.clamp(1.0, widget.maxScale),
      offset: Offset(
        pose.offset.dx.clamp(-maxX, maxX),
        pose.offset.dy.clamp(-maxY, maxY),
      ),
    );
  }

  _ZoomPose _at(double scale, Offset focal, _ZoomPose start) => (
    scale: scale,
    offset: focal + (start.offset - focal) * (scale / start.scale),
  );

  void _step() {
    final t = Curves.easeOutCubic.transform(_anim.value);
    _set((
      scale: _from.scale + (_to.scale - _from.scale) * t,
      offset: Offset.lerp(_from.offset, _to.offset, t)!,
    ));
  }

  void _settle(_ZoomPose target) {
    _anim.stop();
    if (target == _pose.value || MediaQuery.disableAnimationsOf(context)) {
      _set(target);
      return;
    }
    _from = _pose.value;
    _to = target;
    _anim.forward(from: 0);
  }

  void _handleDoubleTap(Size viewport) {
    final cur = _pose.value;
    if (cur.scale > 1.01) {
      _settle(_rest);
    } else {
      final focal = _tap - viewport.center(Offset.zero);
      _settle(_bounded(_at(widget.doubleTapScale, focal, _rest), viewport));
    }
  }

  void _handleScroll(PointerScrollEvent event, Size viewport) {
    if (event.scrollDelta.dy == 0) return;
    _anim.stop();
    final cur = _pose.value;
    final factor = event.scrollDelta.dy < 0 ? 1.16 : (1 / 1.16);
    final nextScale = (cur.scale * factor).clamp(1.0, widget.maxScale);
    final focal = event.localPosition - viewport.center(Offset.zero);
    _set(_bounded(_at(nextScale, focal, cur), viewport));
  }

  @override
  void dispose() {
    _anim.dispose();
    _pose.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, constraints) {
      final viewport = constraints.biggest;
      return Listener(
        onPointerSignal: (signal) {
          if (signal is PointerScrollEvent) {
            _handleScroll(signal, viewport);
          }
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onDoubleTapDown: (d) => _tap = d.localPosition,
          onDoubleTap: () => _handleDoubleTap(viewport),
          onScaleStart: (d) {
            _anim.stop();
            _start = _pose.value;
            _focal = d.localFocalPoint - viewport.center(Offset.zero);
            _pinching = d.pointerCount > 1;
          },
          onScaleUpdate: (d) {
            if (d.pointerCount > 1 || d.scale != 1.0 || _pinching) {
              _pinching = true;
              final nextScale =
                  (_start.scale * d.scale).clamp(0.7, widget.maxScale * 1.2);
              _set(_at(nextScale, _focal, _start));
            } else if (_start.scale > 1.01) {
              final delta =
                  d.localFocalPoint - viewport.center(Offset.zero) - _focal;
              _set(
                _bounded(
                  (scale: _start.scale, offset: _start.offset + delta),
                  viewport,
                ),
              );
            }
          },
          onScaleEnd: (_) {
            _pinching = false;
            final cur = _pose.value;
            if (cur.scale <= 1.01) {
              _settle(_rest);
            } else if (cur.scale > widget.maxScale) {
              _settle(_bounded(_at(widget.maxScale, _focal, _start), viewport));
            } else {
              _settle(_bounded(cur, viewport));
            }
          },
          child: ClipRect(
            child: ValueListenableBuilder<_ZoomPose>(
              valueListenable: _pose,
              builder: (_, pose, child) => Transform(
                alignment: Alignment.center,
                transform: Matrix4.translationValues(
                  pose.offset.dx,
                  pose.offset.dy,
                  0,
                )..scaleByDouble(pose.scale, pose.scale, 1.0, 1.0),
                child: child,
              ),
              child: widget.child,
            ),
          ),
        ),
      );
    },
  );
}
