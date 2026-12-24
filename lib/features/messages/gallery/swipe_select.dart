import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// 根据滑动起止索引与目标勾选态计算新的有序多选集合，严格遵守上限且支持回拉撤销。
Map<String, T> computeGalleryRangeSelection<T>({
  required List<T> items,
  required String Function(T) idOf,
  required Map<String, T> baseSelection,
  required int anchorIndex,
  required int currentIndex,
  required bool selectMode,
  required int limit,
}) {
  final next = <String, T>{...baseSelection};
  if (items.isEmpty) return next;
  final start = math.min(anchorIndex, currentIndex).clamp(0, items.length - 1);
  final end = math.max(anchorIndex, currentIndex).clamp(0, items.length - 1);

  if (selectMode) {
    final forward = currentIndex >= anchorIndex;
    if (forward) {
      for (var i = start; i <= end; i++) {
        final item = items[i];
        final id = idOf(item);
        if (next.containsKey(id)) continue;
        if (next.length >= limit) break;
        next[id] = item;
      }
    } else {
      for (var i = end; i >= start; i--) {
        final item = items[i];
        final id = idOf(item);
        if (next.containsKey(id)) continue;
        if (next.length >= limit) break;
        next[id] = item;
      }
    }
  } else {
    for (var i = start; i <= end; i++) {
      next.remove(idOf(items[i]));
    }
  }
  return next;
}

/// 竖屏照片/视频网格滑动多选包装器（对照 Telegram `ChatAttachAlertPhotoLayout`）：
/// - 触屏支持长按并拖动快速连选/取消；
/// - 桌面端支持鼠标左键按住拖曳快速连选/取消；
/// - 指针靠近网格顶部或底部边缘时自动平滑滚动并实时扩展选中区间。
class GallerySwipeSelectRegion extends StatefulWidget {
  const GallerySwipeSelectRegion({
    required this.scrollController,
    required this.hitTestIndex,
    required this.onStartRange,
    required this.onUpdateRange,
    required this.onEndRange,
    required this.child,
    super.key,
  });

  final ScrollController scrollController;
  final int? Function(Offset globalPosition) hitTestIndex;
  final void Function(int anchorIndex) onStartRange;
  final void Function(int currentIndex) onUpdateRange;
  final VoidCallback onEndRange;
  final Widget child;

  @override
  State<GallerySwipeSelectRegion> createState() =>
      _GallerySwipeSelectRegionState();
}

class _GallerySwipeSelectRegionState extends State<GallerySwipeSelectRegion> {
  static const _edgeZone = 56.0;
  static const _mouseDragThreshold = 10.0;

  final _regionKey = GlobalKey();
  bool _active = false;
  Offset? _mouseDownPos;
  int? _mouseDownIndex;
  Offset? _lastGlobalPos;
  Timer? _autoScrollTimer;
  double _autoScrollVelocity = 0;

  @override
  void dispose() {
    _stopAutoScroll();
    super.dispose();
  }

  void _stopAutoScroll() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
    _autoScrollVelocity = 0;
  }

  void _updateAutoScroll(Offset globalPos) {
    _lastGlobalPos = globalPos;
    final box = _regionKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) {
      _stopAutoScroll();
      return;
    }
    final local = box.globalToLocal(globalPos);
    final h = box.size.height;
    double vel = 0;
    if (local.dy < _edgeZone) {
      final t = ((_edgeZone - local.dy) / _edgeZone).clamp(0.0, 1.0);
      vel = -(4.0 + 14.0 * t);
    } else if (local.dy > h - _edgeZone) {
      final t = ((local.dy - (h - _edgeZone)) / _edgeZone).clamp(0.0, 1.0);
      vel = 4.0 + 14.0 * t;
    }
    _autoScrollVelocity = vel;
    if (vel == 0) {
      _stopAutoScroll();
      return;
    }
    _autoScrollTimer ??= Timer.periodic(
      const Duration(milliseconds: 16),
      (_) {
        if (!_active || !mounted || !widget.scrollController.hasClients) {
          _stopAutoScroll();
          return;
        }
        final pos = widget.scrollController.position;
        final next = (pos.pixels + _autoScrollVelocity).clamp(
          pos.minScrollExtent,
          pos.maxScrollExtent,
        );
        if ((next - pos.pixels).abs() > 0.1) {
          widget.scrollController.jumpTo(next);
          final gp = _lastGlobalPos;
          if (gp != null) {
            final idx = widget.hitTestIndex(gp);
            if (idx != null) widget.onUpdateRange(idx);
          }
        }
      },
    );
  }

  void _begin(int index, Offset globalPos) {
    _active = true;
    widget.onStartRange(index);
    _updateAutoScroll(globalPos);
  }

  void _move(Offset globalPos) {
    if (!_active) return;
    final idx = widget.hitTestIndex(globalPos);
    if (idx != null) widget.onUpdateRange(idx);
    _updateAutoScroll(globalPos);
  }

  void _end() {
    _mouseDownPos = null;
    _mouseDownIndex = null;
    _stopAutoScroll();
    if (!_active) return;
    _active = false;
    widget.onEndRange();
  }

  @override
  Widget build(BuildContext context) => KeyedSubtree(
    key: _regionKey,
    child: Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        if (e.kind == PointerDeviceKind.mouse &&
            (e.buttons & kPrimaryMouseButton) != 0) {
          _mouseDownPos = e.position;
          _mouseDownIndex = widget.hitTestIndex(e.position);
        }
      },
      onPointerMove: (e) {
        if (e.kind == PointerDeviceKind.mouse) {
          if ((e.buttons & kPrimaryMouseButton) == 0) {
            _end();
            return;
          }
          if (_active) {
            _move(e.position);
          } else if (_mouseDownPos != null && _mouseDownIndex != null) {
            if ((e.position - _mouseDownPos!).distance >=
                _mouseDragThreshold) {
              _begin(_mouseDownIndex!, e.position);
              _move(e.position);
            }
          }
        }
      },
      onPointerUp: (_) => _end(),
      onPointerCancel: (_) => _end(),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onLongPressStart: (d) {
          final idx = widget.hitTestIndex(d.globalPosition);
          if (idx != null) {
            _begin(idx, d.globalPosition);
          }
        },
        onLongPressMoveUpdate: (d) => _move(d.globalPosition),
        onLongPressEnd: (_) => _end(),
        onLongPressCancel: _end,
        child: widget.child,
      ),
    ),
  );
}
