import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/theme/theme.dart';

const _white = Color(0xffffffff);

/// 仅控制层随播放进度刷新，视频纹理不参与控件布局。
class VideoControls extends StatefulWidget {
  const VideoControls({required this.player, required this.strings, super.key});
  final VideoPlayerController player;
  final Strings strings;

  @override
  State<VideoControls> createState() => _VideoControlsState();
}

class _VideoControlsState extends State<VideoControls> {
  double? _drag;

  Future<void> _playPause() async {
    final player = widget.player;
    if (player.value.isPlaying) {
      await player.pause();
    } else {
      if (player.value.isCompleted) await player.seekTo(Duration.zero);
      await player.play();
    }
  }

  void _seek(double fraction) => unawaited(
    widget.player.seekTo(
      Duration(
        milliseconds:
            (fraction.clamp(0.0, 1.0) *
                    widget.player.value.duration.inMilliseconds)
                .round(),
      ),
    ),
  );

  String _clock(int seconds) {
    final minutes = (seconds ~/ 60) % 60;
    final hours = seconds ~/ 3600;
    final tail = (seconds % 60).toString().padLeft(2, '0');
    return hours == 0
        ? '$minutes:$tail'
        : '$hours:${minutes.toString().padLeft(2, '0')}:$tail';
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.player,
    builder: (context, video, _) {
      if (video.hasError) {
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            widget.strings('attachmentOpenFailed'),
            style: Tg.text(15, color: _white),
          ),
        );
      }
      final total = video.duration.inMilliseconds;
      final progress =
          _drag ??
          (total <= 0
              ? 0.0
              : (video.position.inMilliseconds / total).clamp(0.0, 1.0));
      final buffered = total <= 0 || video.buffered.isEmpty
          ? 0.0
          : (video.buffered.last.end.inMilliseconds / total).clamp(0.0, 1.0);
      final label = widget.strings(
        video.isPlaying ? 'videoPause' : 'videoPlay',
      );
      final time =
          '${_clock((total * progress) ~/ 1000)} / ${_clock(video.duration.inSeconds)}';
      return DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x00000000), Color(0xcc000000)],
          ),
        ),
        child: SizedBox(
          height: 48,
          child: Row(
            children: [
              SizedBox.square(
                dimension: 48,
                child: TgButton(
                  label: label,
                  padding: EdgeInsets.zero,
                  onPressed: _playPause,
                  child: Center(
                    child: CustomPaint(
                      size: const Size.square(24),
                      painter: _PlayIcon(video.isPlaying),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, bounds) {
                    double fraction(Offset offset) =>
                        ((offset.dx - 6) /
                                (bounds.maxWidth - 12).clamp(
                                  1.0,
                                  double.infinity,
                                ))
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
                        onTapUp: (event) =>
                            _seek(fraction(event.localPosition)),
                        onHorizontalDragStart: (event) => setState(
                          () => _drag = fraction(event.localPosition),
                        ),
                        onHorizontalDragUpdate: (event) => setState(
                          () => _drag = fraction(event.localPosition),
                        ),
                        onHorizontalDragCancel: () =>
                            setState(() => _drag = null),
                        onHorizontalDragEnd: (_) {
                          if (_drag case final position?) _seek(position);
                          setState(() => _drag = null);
                        },
                        child: RepaintBoundary(
                          child: CustomPaint(
                            painter: _Timeline(progress, buffered),
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 8, end: 12),
                child: Text(time, style: Tg.text(12, color: _white)),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _Timeline extends CustomPainter {
  const _Timeline(this.progress, this.buffered);
  final double progress, buffered;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2, width = (size.width - 12).clamp(0.0, size.width);
    final start = Offset(6, y);
    final paint = Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    Offset at(double fraction) => Offset(start.dx + width * fraction, y);
    canvas.drawLine(start, at(1), paint..color = const Color(0x45ffffff));
    canvas.drawLine(
      start,
      at(buffered),
      paint..color = const Color(0x80ffffff),
    );
    canvas.drawLine(start, at(progress), paint..color = _white);
    canvas.drawCircle(at(progress), 5, paint);
  }

  @override
  bool shouldRepaint(_Timeline old) =>
      old.progress != progress || old.buffered != buffered;
}

class _PlayIcon extends CustomPainter {
  const _PlayIcon(this.playing);
  final bool playing;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = _white;
    if (playing) {
      for (final x in [6.0, 14.0]) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, 4, 4, 16),
            const Radius.circular(1),
          ),
          paint,
        );
      }
    } else {
      canvas.drawPath(
        Path()
          ..moveTo(7, 4)
          ..lineTo(20, 12)
          ..lineTo(7, 20)
          ..close(),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_PlayIcon old) => old.playing != playing;
}
