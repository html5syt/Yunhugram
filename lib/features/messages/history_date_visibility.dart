import 'dart:async';

import 'package:flutter/widgets.dart';
import 'history_top_layer.dart';

/// 两端复用动画与计时，分别按滚动状态决定是否显示浮动日期。
class HistoryDateVisibility {
  HistoryDateVisibility({required TickerProvider vsync})
    : _fade = AnimationController(vsync: vsync);

  final AnimationController _fade;
  Animation<double> get opacity => _fade;
  bool disableAnimations = false;
  Timer? _hide;
  bool _disposed = false;
  bool _crossedDay = false;
  double? _pendingDelta;

  void scrollAndroid() {
    _hide?.cancel();
    _setVisible(true, desktop: false);
  }

  void stopAndroid() {
    if (_fade.value > 0 || _fade.isAnimating) {
      _hideAfter(const Duration(milliseconds: 500), desktop: false);
    }
  }

  void scrollDesktop(double delta, HistoryFloatingDate date) {
    final pending = _pendingDelta != null;
    _pendingDelta = delta;
    if (pending) return;
    final previous = date.topDay;
    // 滚动通知早于列表布局，布局完成后再比较日期。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed) return;
      final towardOlder = _pendingDelta! > 0;
      _pendingDelta = null;
      final current = date.topDay;
      if (current == null || previous == null) {
        _hideDesktop();
      } else if (towardOlder) {
        _crossedDay = false;
        _setVisible(true, desktop: true);
        _hideAfter(const Duration(seconds: 1), desktop: true);
      } else if (current != previous) {
        _crossedDay = true;
        _setVisible(true, desktop: true);
        _hideAfter(const Duration(seconds: 3), desktop: true);
      } else if (!_crossedDay) {
        _hideDesktop();
      }
    });
  }

  void _hideAfter(Duration delay, {required bool desktop}) {
    _hide?.cancel();
    _hide = Timer(delay, () {
      _hide = null;
      _crossedDay = false;
      _setVisible(false, desktop: desktop);
    });
  }

  void _hideDesktop() {
    _hide?.cancel();
    _hide = null;
    _crossedDay = false;
    _setVisible(false, desktop: true);
  }

  void _setVisible(bool visible, {required bool desktop}) {
    final target = visible ? 1.0 : 0.0;
    if (disableAnimations) {
      _fade.value = target;
    } else {
      final status = visible
          ? AnimationStatus.forward
          : AnimationStatus.reverse;
      if (_fade.status == status ||
          (!_fade.isAnimating && _fade.value == target)) {
        return;
      }
      _fade.duration = Duration(milliseconds: desktop ? 200 : 150);
      final curve = desktop ? Curves.linear : Curves.easeInOutSine;
      if (visible) {
        _fade.animateTo(target, curve: curve);
      } else {
        _fade.animateBack(target, curve: curve);
      }
    }
  }

  void dispose() {
    _disposed = true;
    _hide?.cancel();
    _fade.dispose();
  }
}
