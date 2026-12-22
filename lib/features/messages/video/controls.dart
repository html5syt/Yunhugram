import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/theme/theme.dart';

/// 复刻 Telegram 媒体查看器视频控制条：桌面端悬浮深色圆角胶囊，移动端底边渐变条，
/// 支持播放/暂停、缓冲与拖拽进度条、静音开关与倍速切换。
class VideoControls extends StatefulWidget {
  const VideoControls({
    required this.controller,
    required this.strings,
    this.desktop = false,
    this.fullscreen = false,
    this.onToggleFullscreen,
    this.onInteraction,
    super.key,
  });

  final VideoPlayerController controller;
  final Strings strings;
  final bool desktop;
  final bool fullscreen;
  final VoidCallback? onToggleFullscreen;
  final VoidCallback? onInteraction;

  @override
  State<VideoControls> createState() => _VideoControlsState();
}

class _VideoControlsState extends State<VideoControls> {
  static const _white = Color(0xffffffff);
  static const _speeds = [1.0, 1.5, 2.0, 0.5];
  double? _drag;
  double _speed = 1.0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_refresh);
  }

  @override
  void didUpdateWidget(covariant VideoControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_refresh);
      widget.controller.addListener(_refresh);
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _playPause() async {
    widget.onInteraction?.call();
    final c = widget.controller;
    final val = c.value;
    if (val.isPlaying) {
      await c.pause();
    } else {
      if (val.duration > Duration.zero && val.position >= val.duration) {
        await c.seekTo(Duration.zero);
      }
      await c.play();
    }
  }

  Future<void> _toggleMute() async {
    widget.onInteraction?.call();
    final muted = widget.controller.value.volume <= 0.01;
    await widget.controller.setVolume(muted ? 1.0 : 0.0);
  }

  Future<void> _cycleSpeed() async {
    widget.onInteraction?.call();
    final idx = _speeds.indexOf(_speed);
    final next = _speeds[(idx + 1) % _speeds.length];
    _speed = next;
    await widget.controller.setPlaybackSpeed(next);
    if (mounted) setState(() {});
  }

  void _seek(double fraction) {
    widget.onInteraction?.call();
    final totalMs = widget.controller.value.duration.inMilliseconds;
    if (totalMs <= 0) return;
    unawaited(
      widget.controller.seekTo(
        Duration(milliseconds: (fraction.clamp(0.0, 1.0) * totalMs).round()),
      ),
    );
  }

  String _clock(int seconds) {
    final safe = seconds < 0 ? 0 : seconds;
    final minutes = (safe ~/ 60) % 60;
    final hours = safe ~/ 3600;
    final tail = (safe % 60).toString().padLeft(2, '0');
    return hours == 0
        ? '$minutes:$tail'
        : '$hours:${minutes.toString().padLeft(2, '0')}:$tail';
  }

  String _speedLabel(double value) =>
      value == value.roundToDouble() ? '${value.round()}x' : '${value}x';

  @override
  Widget build(BuildContext context) {
    final state = widget.controller.value;
    if (state.hasError) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          widget.strings('attachmentOpenFailed'),
          style: Tg.text(15, color: _white),
        ),
      );
    }
    final total = state.duration.inMilliseconds;
    final progress =
        _drag ??
        (total <= 0
            ? 0.0
            : (state.position.inMilliseconds / total).clamp(0.0, 1.0));
    var bufferedEndMs = 0;
    for (final range in state.buffered) {
      final end = range.end.inMilliseconds;
      if (end > bufferedEndMs) bufferedEndMs = end;
    }
    final buffered = total <= 0 ? 0.0 : (bufferedEndMs / total).clamp(0.0, 1.0);
    final label = widget.strings(state.isPlaying ? 'videoPause' : 'videoPlay');
    final time =
        '${_clock((total * progress) ~/ 1000)} / ${_clock(state.duration.inSeconds)}';
    final muted = state.volume <= 0.01;
    final row = SizedBox(
      height: widget.desktop ? 48 : 50,
      child: Row(
        children: [
          SizedBox.square(
            dimension: 44,
            child: TgButton(
              label: label,
              radius: 22,
              padding: EdgeInsets.zero,
              highlightColor: const Color(0x28ffffff),
              onPressed: _playPause,
              child: Center(
                child: CustomPaint(
                  size: const Size.square(22),
                  painter: _PlayIcon(state.isPlaying),
                ),
              ),
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, bounds) {
                double fraction(Offset offset) =>
                    ((offset.dx - 6) /
                            (bounds.maxWidth - 12).clamp(1.0, double.infinity))
                        .clamp(0.0, 1.0);
                return Semantics(
                  slider: true,
                  value: time,
                  onIncrease: total <= 0
                      ? null
                      : () => _seek(progress + 5000 / total),
                  onDecrease: total <= 0
                      ? null
                      : () => _seek(progress - 5000 / total),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (event) => _seek(fraction(event.localPosition)),
                    onHorizontalDragStart: (event) {
                      widget.onInteraction?.call();
                      setState(() => _drag = fraction(event.localPosition));
                    },
                    onHorizontalDragUpdate: (event) =>
                        setState(() => _drag = fraction(event.localPosition)),
                    onHorizontalDragCancel: () => setState(() => _drag = null),
                    onHorizontalDragEnd: (_) {
                      if (_drag case final position?) _seek(position);
                      setState(() => _drag = null);
                    },
                    child: CustomPaint(
                      painter: _TimelinePainter(progress, buffered),
                      child: const SizedBox.expand(),
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              time,
              style: Tg.text(12, color: const Color(0xffe6ebf2)),
            ),
          ),
          TgButton(
            label: _speedLabel(_speed),
            radius: 14,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            highlightColor: const Color(0x28ffffff),
            onPressed: _cycleSpeed,
            child: Text(
              _speedLabel(_speed),
              style: Tg.text(12, color: _white, weight: FontWeight.w600),
            ),
          ),
          SizedBox.square(
            dimension: 40,
            child: TgButton(
              label: widget.strings(muted ? 'videoUnmute' : 'videoMute'),
              radius: 20,
              padding: EdgeInsets.zero,
              highlightColor: const Color(0x28ffffff),
              onPressed: _toggleMute,
              child: Center(
                child: CustomPaint(
                  size: const Size.square(20),
                  painter: _VolumeIcon(muted: muted),
                ),
              ),
            ),
          ),
          if (widget.desktop && widget.onToggleFullscreen != null)
            SizedBox.square(
              dimension: 40,
              child: TgButton(
                label: widget.strings(
                  widget.fullscreen ? 'videoExitFullscreen' : 'videoFullscreen',
                ),
                radius: 20,
                padding: EdgeInsets.zero,
                highlightColor: const Color(0x28ffffff),
                onPressed: () {
                  widget.onInteraction?.call();
                  widget.onToggleFullscreen?.call();
                },
                child: Center(
                  child: CustomPaint(
                    size: const Size.square(18),
                    painter: _FullscreenIcon(fullscreen: widget.fullscreen),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    if (widget.desktop) {
      return ConstrainedBox(
        constraints: BoxConstraints(maxWidth: widget.fullscreen ? 720 : 560),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xcc14181e),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0x1fffffff)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: row,
          ),
        ),
      );
    }
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Color(0xcc000000)],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: row,
      ),
    );
  }
}

class _PlayIcon extends CustomPainter {
  const _PlayIcon(this.playing);
  final bool playing;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..isAntiAlias = true
      ..color = const Color(0xffffffff);
    final c = size.center(Offset.zero);
    if (playing) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: c.translate(-4, 0), width: 3.4, height: 13),
          const Radius.circular(1.4),
        ),
        paint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: c.translate(4, 0), width: 3.4, height: 13),
          const Radius.circular(1.4),
        ),
        paint,
      );
      return;
    }
    final path = Path()
      ..moveTo(c.dx - 4.5, c.dy - 7)
      ..lineTo(c.dx + 7, c.dy)
      ..lineTo(c.dx - 4.5, c.dy + 7)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_PlayIcon old) => old.playing != playing;
}

class _VolumeIcon extends CustomPainter {
  const _VolumeIcon({required this.muted});
  final bool muted;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final fill = Paint()
      ..isAntiAlias = true
      ..color = const Color(0xffffffff);
    final speaker = Path()
      ..moveTo(c.dx - 7, c.dy - 2.6)
      ..lineTo(c.dx - 3.2, c.dy - 2.6)
      ..lineTo(c.dx + 1.2, c.dy - 6.2)
      ..lineTo(c.dx + 1.2, c.dy + 6.2)
      ..lineTo(c.dx - 3.2, c.dy + 2.6)
      ..lineTo(c.dx - 7, c.dy + 2.6)
      ..close();
    canvas.drawPath(speaker, fill);
    final stroke = Paint()
      ..isAntiAlias = true
      ..color = const Color(0xffffffff)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    if (muted) {
      canvas.drawLine(
        Offset(c.dx + 3.5, c.dy - 3.0),
        Offset(c.dx + 8.0, c.dy + 3.0),
        stroke,
      );
      canvas.drawLine(
        Offset(c.dx + 8.0, c.dy - 3.0),
        Offset(c.dx + 3.5, c.dy + 3.0),
        stroke,
      );
    } else {
      canvas.drawArc(
        Rect.fromCircle(center: Offset(c.dx + 1.5, c.dy), radius: 4.5),
        -0.75,
        1.5,
        false,
        stroke,
      );
      canvas.drawArc(
        Rect.fromCircle(center: Offset(c.dx + 1.5, c.dy), radius: 7.5),
        -0.75,
        1.5,
        false,
        stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_VolumeIcon old) => old.muted != muted;
}

class _TimelinePainter extends CustomPainter {
  const _TimelinePainter(this.progress, this.buffered);
  final double progress, buffered;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    const pad = 6.0;
    final width = (size.width - pad * 2).clamp(0.0, double.infinity);
    final paint = Paint()..isAntiAlias = true;
    void track(double fraction, Color color) => canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(pad, y - 1.5, width * fraction.clamp(0.0, 1.0), 3),
        const Radius.circular(1.5),
      ),
      paint..color = color,
    );
    track(1, const Color(0x4dffffff));
    track(buffered, const Color(0x88ffffff));
    track(progress, const Color(0xffffffff));
    canvas.drawCircle(
      Offset(pad + width * progress.clamp(0.0, 1.0), y),
      5.5,
      paint..color = const Color(0xffffffff),
    );
  }

  @override
  bool shouldRepaint(_TimelinePainter old) =>
      old.progress != progress || old.buffered != buffered;
}

class _FullscreenIcon extends CustomPainter {
  const _FullscreenIcon({required this.fullscreen});
  final bool fullscreen;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..isAntiAlias = true
      ..color = const Color(0xffffffff)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final w = size.width;
    final h = size.height;
    const m = 2.0;
    const arm = 4.6;
    if (!fullscreen) {
      // 四角向外展开的全屏图标
      canvas.drawPath(
        Path()
          ..moveTo(m, m + arm)
          ..lineTo(m, m)
          ..lineTo(m + arm, m)
          ..moveTo(w - m - arm, m)
          ..lineTo(w - m, m)
          ..lineTo(w - m, m + arm)
          ..moveTo(w - m, h - m - arm)
          ..lineTo(w - m, h - m)
          ..lineTo(w - m - arm, h - m)
          ..moveTo(m + arm, h - m)
          ..lineTo(m, h - m)
          ..lineTo(m, h - m - arm),
        p,
      );
    } else {
      // 四角向内收起的退出全屏图标
      canvas.drawPath(
        Path()
          ..moveTo(m, m + arm)
          ..lineTo(m + arm, m + arm)
          ..lineTo(m + arm, m)
          ..moveTo(w - m - arm, m)
          ..lineTo(w - m - arm, m + arm)
          ..lineTo(w - m, m + arm)
          ..moveTo(w - m, h - m - arm)
          ..lineTo(w - m - arm, h - m - arm)
          ..lineTo(w - m - arm, h - m)
          ..moveTo(m + arm, h - m)
          ..lineTo(m + arm, h - m - arm)
          ..lineTo(m, h - m - arm),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_FullscreenIcon old) => old.fullscreen != fullscreen;
}
