import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 复刻 Telegram `ChatActivity.drawReplyButton` 的轻量自绘左滑回复控制器。
///
/// 直接在 `RenderMessageBubble` 内驱动位移和回复圆钮绘制，不为列表项增加任何子控件，
/// 且仅在明确水平左滑时介入，不与纵向列表滚动争夺手势。
class BubbleSwipeReply {
  BubbleSwipeReply(this._repaint);

  static const _revealStart = 20.0;
  static const _triggerAt = 50.0;
  static const _maxDrag = 72.0;
  static const _snapMs = 220;

  final VoidCallback _repaint;

  double offset = 0;
  int? _pointer;
  Offset? _downPos;
  bool _tracking = false;
  bool _triggered = false;
  double _snapFrom = 0;
  Duration? _snapStart;
  Ticker? _ticker;
  VoidCallback? onReply;
  bool desktop = false;
  bool reduceMotion = false;

  DateTime? _lastTapAt;
  Offset? _lastTapPos;

  bool get isActive => offset != 0 || _tracking;

  /// 处理原始指针事件，避免与垂直列表滚动发生手势冲突。
  void handlePointer(PointerEvent event) {
    if (onReply == null) return;
    if (desktop) {
      if (event is PointerDownEvent &&
          (event.buttons & kPrimaryMouseButton) != 0) {
        final now = DateTime.now();
        final last = _lastTapAt;
        final pos = _lastTapPos;
        if (last != null &&
            pos != null &&
            now.difference(last) <= const Duration(milliseconds: 320) &&
            (event.localPosition - pos).distance <= 16) {
          _lastTapAt = null;
          _lastTapPos = null;
          onReply?.call();
        } else {
          _lastTapAt = now;
          _lastTapPos = event.localPosition;
        }
      }
      return;
    }
    if (event is PointerDownEvent) {
      _stopSnap();
      _pointer = event.pointer;
      _downPos = event.localPosition;
      _tracking = false;
      _triggered = false;
    } else if (event is PointerMoveEvent && event.pointer == _pointer) {
      final start = _downPos;
      if (start == null) return;
      final total = event.localPosition - start;
      if (!_tracking) {
        if (total.dy.abs() > 14 && total.dy.abs() > total.dx.abs()) {
          _pointer = null;
          return;
        }
        if (total.dx < -10 && total.dx.abs() > total.dy.abs() * 1.4) {
          _tracking = true;
        } else {
          return;
        }
      }
      final resistance = offset < -_triggerAt ? 0.35 : 0.85;
      final next = (offset + event.delta.dx * resistance).clamp(-_maxDrag, 0.0);
      if (next != offset) {
        final crossed = !_triggered && -next >= _triggerAt;
        if (crossed) {
          _triggered = true;
          HapticFeedback.lightImpact();
        } else if (_triggered && -next < _triggerAt - 6) {
          _triggered = false;
        }
        offset = next;
        _repaint();
      }
    } else if ((event is PointerUpEvent || event is PointerCancelEvent) &&
        event.pointer == _pointer) {
      _pointer = null;
      _downPos = null;
      final shouldReply = event is PointerUpEvent && _triggered;
      _tracking = false;
      _triggered = false;
      if (offset != 0) _startSnap();
      if (shouldReply) onReply?.call();
    }
  }

  void _startSnap() {
    if (reduceMotion) {
      offset = 0;
      _repaint();
      return;
    }
    _snapFrom = offset;
    _snapStart = null;
    _ticker ??= Ticker(_onTick);
    if (!_ticker!.isActive) _ticker!.start();
  }

  void _onTick(Duration elapsed) {
    _snapStart ??= elapsed;
    final t = ((elapsed - _snapStart!).inMilliseconds / _snapMs).clamp(0.0, 1.0);
    final eased = Curves.easeOutCubic.transform(t);
    offset = _snapFrom * (1 - eased);
    _repaint();
    if (t >= 1.0) {
      offset = 0;
      _stopSnap();
    }
  }

  void _stopSnap() {
    _ticker?.stop();
    _snapStart = null;
  }

  /// 在气泡右侧绘制 Telegram 风格的 32 dp 圆形回复进度环与白色箭头。
  void paintBadge(Canvas canvas, Size size) {
    final drag = -offset;
    if (drag <= _revealStart * 0.5) return;
    final progress = ((drag - _revealStart) / (_triggerAt - _revealStart))
        .clamp(0.0, 1.0);
    final filled = _triggered || progress >= 1.0;
    final center = Offset(size.width - 28, size.height / 2);
    final radius = 16.0 * (0.65 + 0.35 * progress);
    if (filled) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..isAntiAlias = true
          ..color = const Color(0x66000000).withValues(alpha: 0.42 * progress),
      );
    } else {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius - 1),
        -math.pi / 2,
        math.pi * 2 * progress,
        false,
        Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = const Color(0x88000000).withValues(alpha: 0.55 * progress),
      );
    }
    final arrow = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xffffffff).withValues(alpha: progress);
    final s = 0.75 + 0.25 * progress;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(s);
    final path = Path()
      ..moveTo(-1, -4.5)
      ..lineTo(-5.5, 0)
      ..lineTo(-1, 4.5)
      ..moveTo(-5.5, 0)
      ..lineTo(2.5, 0)
      ..quadraticBezierTo(6, 0, 6, 4);
    canvas.drawPath(path, arrow);
    canvas.restore();
  }

  void dispose() {
    _ticker?.dispose();
    _ticker = null;
  }
}
