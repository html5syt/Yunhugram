import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 复刻 Telegram `ChatActivity.drawReplyButton`：移动端左滑气泡触发回复，桌面端双击气泡回复。
class SwipeToReply extends StatefulWidget {
  const SwipeToReply({
    required this.enabled,
    required this.desktop,
    required this.onReply,
    required this.child,
    super.key,
  });

  final bool enabled;
  final bool desktop;
  final VoidCallback onReply;
  final Widget child;

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply>
    with SingleTickerProviderStateMixin {
  static const _revealStart = 20.0;
  static const _triggerAt = 50.0;
  static const _maxDrag = 72.0;

  AnimationController? _snap;

  double _offset = 0;
  double _snapFrom = 0;
  bool _triggered = false;

  AnimationController _ensureSnap() => _snap ??= AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  )..addListener(_onSnapTick);

  void _onSnapTick() {
    final value = _snap?.value ?? 1.0;
    final t = Curves.easeOutCubic.transform(value);
    setState(() => _offset = _snapFrom * (1 - t));
  }

  @override
  void dispose() {
    _snap?.dispose();
    super.dispose();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!widget.enabled || widget.desktop) return;
    if (_snap?.isAnimating == true) _snap!.stop();
    final delta = details.primaryDelta ?? 0;
    // 超过阈值后施加橡皮筋阻尼，贴近 Telegram 原版手感。
    final resistance = _offset < -_triggerAt ? 0.35 : 0.85;
    final next = (_offset + delta * resistance).clamp(-_maxDrag, 0.0);
    if (next != _offset) {
      final crossed = !_triggered && -next >= _triggerAt;
      if (crossed) {
        _triggered = true;
        HapticFeedback.lightImpact();
      } else if (_triggered && -next < _triggerAt - 6) {
        _triggered = false;
      }
      setState(() => _offset = next);
    }
  }

  void _onDragEnd([DragEndDetails? _]) {
    if (_offset == 0) return;
    final shouldReply = _triggered;
    _triggered = false;
    _snapFrom = _offset;
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() => _offset = 0);
    } else {
      _ensureSnap().forward(from: 0);
    }
    if (shouldReply) widget.onReply();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    if (widget.desktop) {
      return GestureDetector(
        behavior: HitTestBehavior.translucent,
        onDoubleTap: widget.onReply,
        child: widget.child,
      );
    }
    final drag = -_offset;
    final progress = ((drag - _revealStart) / (_triggerAt - _revealStart))
        .clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: _onDragUpdate,
      onHorizontalDragEnd: _onDragEnd,
      onHorizontalDragCancel: _onDragEnd,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Transform.translate(
            offset: Offset(_offset, 0),
            child: widget.child,
          ),
          if (drag > _revealStart * 0.5)
            Positioned(
              right: 12,
              top: 0,
              bottom: 0,
              child: IgnorePointer(
                child: Center(
                  child: CustomPaint(
                    size: const Size.square(32),
                    painter: _ReplyBadgePainter(
                      progress: progress,
                      filled: _triggered || progress >= 1,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ReplyBadgePainter extends CustomPainter {
  const _ReplyBadgePainter({required this.progress, required this.filled});

  final double progress;
  final bool filled;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = 16.0 * (0.65 + 0.35 * progress);
    final circlePaint = Paint()
      ..isAntiAlias = true
      ..color = const Color(0x66000000).withValues(alpha: 0.42 * progress);
    if (filled) {
      canvas.drawCircle(center, radius, circlePaint);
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
    // 绘制居中白色回复箭头。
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

  @override
  bool shouldRepaint(_ReplyBadgePainter old) =>
      old.progress != progress || old.filled != filled;
}
