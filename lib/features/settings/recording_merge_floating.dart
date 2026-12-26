import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/theme/theme.dart';
import 'recording_merge_manager.dart';

/// 严格对齐竖屏视频通话最小化悬浮窗（MobileCallPipOverlay）样式与交互行为：
/// 58px 渐变圆球、2.6 秒空闲自动贴边半隐藏（透明度 0.56、露出 50%）、点击先唤醒再展开控制卡片、
/// 支持全屏拖动并松手吸附到左右屏边。
class RecordingMergePipOverlay extends StatefulWidget {
  const RecordingMergePipOverlay({
    required this.strings,
    required this.onExpand,
    super.key,
  });

  final Strings strings;
  final VoidCallback onExpand;

  @override
  State<RecordingMergePipOverlay> createState() =>
      _RecordingMergePipOverlayState();
}

class _RecordingMergePipOverlayState extends State<RecordingMergePipOverlay> {
  static const double _bubbleSize = 58.0;
  static const _idleDelay = Duration(milliseconds: 2600);
  bool _dockedRight = true;
  double _topFraction = 0.62;
  Offset? _dragPos;
  bool _popupOpen = false;
  bool _idleTucked = false;
  Timer? _idleTimer;

  void _scheduleIdleTuck() {
    _idleTimer?.cancel();
    if (_popupOpen || _dragPos != null) return;
    _idleTimer = Timer(_idleDelay, () {
      if (!mounted || _popupOpen || _dragPos != null) return;
      setState(() => _idleTucked = true);
    });
  }

  void _wakeBubble({bool scheduleAgain = true}) {
    _idleTimer?.cancel();
    _idleTimer = null;
    _idleTucked = false;
    if (scheduleAgain) _scheduleIdleTuck();
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    super.dispose();
  }

  List<Color> _bubbleGradient(RecordingMergeManager mgr) {
    if (mgr.state == 'completed') {
      return const [Color(0xff3bc76e), Color(0xff239e56)];
    }
    if (mgr.state == 'failed') {
      return const [Color(0xffe05a5a), Color(0xffb83232)];
    }
    if (mgr.isPaused) {
      return const [Color(0xff5a6f84), Color(0xff3e5062)];
    }
    return const [Color(0xff389be8), Color(0xff2279c9)];
  }

  @override
  Widget build(BuildContext context) {
    final mgr = RecordingMergeManager.instance;
    return ListenableBuilder(
      listenable: mgr,
      builder: (context, _) {
        if (!mgr.showFloatingOverlay) {
          _popupOpen = false;
          _idleTucked = false;
          _idleTimer?.cancel();
          _idleTimer = null;
          return const SizedBox.shrink();
        }
        if (!_idleTucked &&
            _idleTimer == null &&
            !_popupOpen &&
            _dragPos == null) {
          _scheduleIdleTuck();
        }
        return LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth;
            final maxH = constraints.maxHeight;
            final clampedTop = (maxH * _topFraction)
                .clamp(88.0, math.max(88.0, maxH - 130.0))
                .toDouble();
            final tucked = _idleTucked && !_popupOpen && _dragPos == null;
            final snappedLeft = _dockedRight
                ? (tucked ? maxW - _bubbleSize * 0.50 : maxW - _bubbleSize + 6)
                : (tucked ? -_bubbleSize * 0.50 : -6.0);
            final pos = _dragPos ?? Offset(snappedLeft, clampedTop);
            final onRight = pos.dx + _bubbleSize / 2 >= maxW / 2;

            final cardWidth = math.min(256.0, maxW - _bubbleSize - 32);
            final cardLeft =
                (onRight
                        ? (pos.dx - cardWidth - 10)
                            .clamp(12.0, maxW - cardWidth - 12)
                        : (pos.dx + _bubbleSize + 10)
                            .clamp(12.0, maxW - cardWidth - 12))
                    .toDouble();
            final cardTop = (pos.dy - 48)
                .clamp(72.0, math.max(72.0, maxH - 220))
                .toDouble();
            final animDuration = _dragPos != null
                ? Duration.zero
                : const Duration(milliseconds: 260);
            final pct = (mgr.progress * 100).round().clamp(0, 100);

            return Stack(
              children: [
                if (_popupOpen)
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: () => setState(() {
                        _popupOpen = false;
                        _scheduleIdleTuck();
                      }),
                    ),
                  ),
                if (_popupOpen)
                  Positioned(
                    left: cardLeft,
                    top: cardTop,
                    width: cardWidth,
                    child: _MergePipCard(
                      mgr: mgr,
                      strings: widget.strings,
                      onExpand: () {
                        setState(() => _popupOpen = false);
                        mgr.restoreFromFloating();
                        widget.onExpand();
                      },
                      onDismissFinished: () {
                        setState(() => _popupOpen = false);
                        mgr.clearFinished();
                      },
                    ),
                  ),
                AnimatedPositioned(
                  duration: animDuration,
                  curve: Curves.easeOutCubic,
                  left: pos.dx,
                  top: pos.dy,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 240),
                    opacity: tucked ? 0.56 : 1.0,
                    child: GestureDetector(
                      key: const ValueKey('recording_merge_pip_bubble'),
                      onTap: () => setState(() {
                        if (_idleTucked) {
                          _wakeBubble(scheduleAgain: true);
                          return;
                        }
                        _popupOpen = !_popupOpen;
                        _wakeBubble(scheduleAgain: !_popupOpen);
                      }),
                      onPanStart: (_) => setState(() {
                        _popupOpen = false;
                        _wakeBubble(scheduleAgain: false);
                        _dragPos = pos;
                      }),
                      onPanUpdate: (d) => setState(() {
                        final cur = _dragPos ?? pos;
                        _dragPos = Offset(
                          (cur.dx + d.delta.dx)
                              .clamp(-10.0, maxW - _bubbleSize + 10),
                          (cur.dy + d.delta.dy)
                              .clamp(64.0, math.max(64.0, maxH - 110.0)),
                        );
                      }),
                      onPanEnd: (_) {
                        setState(() {
                          final cur = _dragPos ?? pos;
                          _dockedRight = cur.dx + _bubbleSize / 2 >= maxW / 2;
                          _topFraction = (cur.dy / math.max(1.0, maxH))
                              .clamp(0.12, 0.82);
                          _dragPos = null;
                        });
                        _scheduleIdleTuck();
                      },
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: _bubbleGradient(mgr),
                          ),
                          border: Border.all(
                            color: const Color(0x44ffffff),
                            width: 1.5,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x55000000),
                              blurRadius: 14,
                              offset: Offset(0, 4),
                            ),
                          ],
                        ),
                        child: SizedBox.square(
                          dimension: _bubbleSize,
                          child: CustomPaint(
                            painter: _ProgressRingPainter(
                              progress: mgr.progress,
                              trackColor: const Color(0x38ffffff),
                              ringColor: const Color(0xffffffff),
                            ),
                            child: Center(
                              child: Text(
                                mgr.state == 'completed'
                                    ? '100%'
                                    : mgr.isPaused
                                    ? '||'
                                    : '$pct%',
                                style: Tg.text(
                                  12,
                                  color: const Color(0xffffffff),
                                  weight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _MergePipCard extends StatelessWidget {
  const _MergePipCard({
    required this.mgr,
    required this.strings,
    required this.onExpand,
    required this.onDismissFinished,
  });

  final RecordingMergeManager mgr;
  final Strings strings;
  final VoidCallback onExpand;
  final VoidCallback onDismissFinished;

  String _stateLabel() => switch (mgr.state) {
    'running' => strings('mergeStateRunning'),
    'paused' => strings('mergeStatePaused'),
    'completed' => strings('mergeStateCompleted'),
    'cancelled' => strings('mergeStateCancelled'),
    'failed' => strings('mergeStateFailed'),
    _ => strings('mergeCallRecording'),
  };

  @override
  Widget build(BuildContext context) {
    final pct = (mgr.progress * 100).round().clamp(0, 100);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xe8274d6e),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x28ffffff), width: 1),
        boxShadow: const [
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${_stateLabel()} $pct%',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tg.text(
                      14.5,
                      color: const Color(0xffffffff),
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  mgr.format.toUpperCase(),
                  style: Tg.text(12, color: const Color(0xffb9d4ec)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                height: 5,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const ColoredBox(color: Color(0x36ffffff)),
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: mgr.progress.clamp(0.0, 1.0),
                      child: ColoredBox(
                        color: mgr.state == 'failed'
                            ? const Color(0xffff7a7a)
                            : mgr.state == 'completed'
                            ? const Color(0xff3bc76e)
                            : const Color(0xffffffff),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (mgr.isActive)
                  TgButton(
                    label: mgr.isPaused
                        ? strings('mergeResumeAction')
                        : strings('mergePauseAction'),
                    radius: 8,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    highlightColor: const Color(0x30ffffff),
                    onPressed: () =>
                        unawaited(mgr.isPaused ? mgr.resume() : mgr.pause()),
                    child: Text(
                      mgr.isPaused
                          ? strings('mergeResumeAction')
                          : strings('mergePauseAction'),
                      style: Tg.text(
                        12.5,
                        color: const Color(0xffffffff),
                        weight: FontWeight.w600,
                      ),
                    ),
                  ),
                if (mgr.isActive)
                  TgButton(
                    label: strings('mergeCancelAction'),
                    radius: 8,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    highlightColor: const Color(0x30ffffff),
                    onPressed: () => unawaited(mgr.cancel()),
                    child: Text(
                      strings('cancel'),
                      style: Tg.text(
                        12.5,
                        color: const Color(0xffff8f8f),
                        weight: FontWeight.w600,
                      ),
                    ),
                  ),
                if (!mgr.isActive)
                  TgButton(
                    label: strings('mergeClose'),
                    radius: 8,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    highlightColor: const Color(0x30ffffff),
                    onPressed: onDismissFinished,
                    child: Text(
                      strings('mergeClose'),
                      style: Tg.text(12.5, color: const Color(0xffb9d4ec)),
                    ),
                  ),
                TgButton(
                  label: strings('mergeExpandWindow'),
                  radius: 8,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  highlightColor: const Color(0x30ffffff),
                  onPressed: onExpand,
                  child: Text(
                    strings('mergeExpandWindow'),
                    style: Tg.text(
                      12.5,
                      color: const Color(0xffffffff),
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ProgressRingPainter extends CustomPainter {
  const _ProgressRingPainter({
    required this.progress,
    required this.trackColor,
    required this.ringColor,
  });

  final double progress;
  final Color trackColor;
  final Color ringColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 4.5;
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0;
    canvas.drawCircle(center, radius, trackPaint);

    final sweep = (progress.clamp(0.0, 1.0)) * math.pi * 2;
    if (sweep > 0) {
      final ringPaint = Paint()
        ..color = ringColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        sweep,
        false,
        ringPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ProgressRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.ringColor != ringColor ||
      oldDelegate.trackColor != trackColor;
}
