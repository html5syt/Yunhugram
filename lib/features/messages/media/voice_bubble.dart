import 'dart:math' as math;

import 'package:flutter/painting.dart';

import '../../../ui/painting/text_layout.dart';
import '../../../ui/theme/theme.dart';
import '../attachment_kind.dart';
import '../voice/voice_playback.dart';
import '../voice/voice_waveform.dart';

/// 复刻 Telegram `ChatMessageCell` 与 `SeekBarWaveform` 的自绘语音气泡内容。
class BubbleVoicePainter {
  BubbleVoicePainter(this._repaint);

  final VoidCallback _repaint;
  final _duration = TgTextLayout();
  final _paint = Paint()..isAntiAlias = true;

  Uri? _uri;

  /// 计算语音气泡内波形条可拖动区域，供指针命中和进度计算使用。
  static Rect waveformRect(Rect bounds, {required bool rtl, required bool desktop}) {
    final leading = desktop ? 52.0 : 54.0;
    final left = rtl ? bounds.left + 4 : bounds.left + leading;
    final right = rtl ? bounds.right - leading : bounds.right - 4;
    return Rect.fromLTRB(left, bounds.top + 4, math.max(left, right), bounds.top + 24);
  }

  /// 按语音时长计算贴近 Telegram 的气泡内容宽度（168 dp 至 238 dp）。
  static double preferredWidth(int seconds, double available) {
    final target = 168.0 + math.min(seconds, 60) / 60.0 * 70.0;
    return math.min(available, target);
  }

  void bind(Uri? uri) {
    if (_uri == uri) return;
    if (_uri != null) {
      VoiceWaveformCache.instance.unsubscribe(_uri!, _repaint);
    }
    _uri = uri;
    if (uri != null) {
      VoiceWaveformCache.instance.request(uri, _repaint);
    }
  }

  void paint(
    Canvas canvas,
    Rect bounds,
    ChatMedia media,
    VoicePlaybackState? playback,
    CellEnvironment env, {
    required bool outgoing,
    required bool dark,
    required Color accent,
    required TgBubbleColors colors,
    required bool desktop,
  }) {
    final rtl = env.direction == TextDirection.rtl;
    final radius = desktop ? 21.0 : 22.0;
    final center = Offset(
      rtl ? bounds.right - radius : bounds.left + radius,
      bounds.center.dy,
    );

    // 对照 ThemeColors.java 与 night.attheme 选取收发语音的日夜配色。
    final Color buttonFill;
    final Color glyphColor;
    final Color unplayed;
    final Color played;
    if (outgoing) {
      if (dark) {
        buttonFill = const Color(0xffffffff);
        glyphColor = colors.fill;
        unplayed = const Color(0x80ffffff);
        played = const Color(0xffffffff);
      } else {
        buttonFill = const Color(0xff78c272);
        glyphColor = const Color(0xffffffff);
        unplayed = const Color(0xffbbe3ac);
        played = const Color(0xff78c272);
      }
    } else {
      buttonFill = dark ? const Color(0xff64b5ef) : accent;
      glyphColor = const Color(0xffffffff);
      unplayed = dark ? const Color(0xff636363) : const Color(0xffdee5eb);
      played = dark ? const Color(0xff64b5ef) : accent;
    }

    // 绘制 44 dp（桌面 42 dp）圆形播放/暂停按钮。
    canvas.drawCircle(center, radius, _paint..color = buttonFill);
    final isPlaying = playback?.playing == true;
    _paintGlyph(canvas, center, glyphColor, playing: isPlaying);

    // 绘制 SeekBarWaveform 柱状波形（2 dp 宽、1 dp 间距、2..14 dp 高度）。
    final waveRect = waveformRect(bounds, rtl: rtl, desktop: desktop);
    if (waveRect.width > 6) {
      final bars = media.uri == null
          ? null
          : VoiceWaveformCache.instance.peek(media.uri!);
      final progress = playback?.progress ?? 0.0;
      _paintWaveform(
        canvas,
        waveRect,
        bars,
        progress: progress,
        played: played,
        unplayed: unplayed,
      );
    }

    // 绘制时长或当前已播时间。
    final label = _formatDuration(media.seconds, playback);
    final leading = desktop ? 52.0 : 54.0;
    final textWidth = bounds.width - leading;
    if (textWidth > 0) {
      _duration.layout(
        label,
        Tg.text(12, color: colors.time),
        env,
        textWidth,
      );
      _duration.paint(
        canvas,
        Offset(
          rtl ? bounds.right - leading - _duration.width : bounds.left + leading,
          bounds.top + 28,
        ),
      );
    }
  }

  void _paintGlyph(
    Canvas canvas,
    Offset center,
    Color color, {
    required bool playing,
  }) {
    _paint.color = color;
    if (playing) {
      const barWidth = 3.5;
      const barHeight = 14.0;
      const gap = 4.0;
      final left = center.dx - barWidth - gap / 2;
      final right = center.dx + gap / 2;
      final top = center.dy - barHeight / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, top, barWidth, barHeight),
          const Radius.circular(1.5),
        ),
        _paint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(right, top, barWidth, barHeight),
          const Radius.circular(1.5),
        ),
        _paint,
      );
      return;
    }
    final path = Path()
      ..moveTo(center.dx - 4.5, center.dy - 7.5)
      ..lineTo(center.dx + 8.0, center.dy)
      ..lineTo(center.dx - 4.5, center.dy + 7.5)
      ..close();
    canvas.drawPath(path, _paint);
  }

  void _paintWaveform(
    Canvas canvas,
    Rect rect,
    List<double>? samples, {
    required double progress,
    required Color played,
    required Color unplayed,
  }) {
    const barWidth = 2.0;
    const step = 3.0;
    const minHeight = 2.0;
    const maxHeight = 14.0;
    final count = math.max(1, (rect.width / step).floor());
    final bottom = rect.bottom - 2;
    final splitX = rect.left + rect.width * progress.clamp(0.0, 1.0);

    void drawBars(Color color) {
      _paint.color = color;
      for (var i = 0; i < count; i++) {
        final x = rect.left + i * step;
        final amp = samples == null || samples.isEmpty
            ? 0.12
            : samples[(i * samples.length) ~/ count];
        final h = minHeight + (maxHeight - minHeight) * amp;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, bottom - h, barWidth, h),
            const Radius.circular(1),
          ),
          _paint,
        );
      }
    }

    drawBars(unplayed);
    if (progress > 0) {
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(rect.left, rect.top, splitX, rect.bottom));
      drawBars(played);
      canvas.restore();
    }
  }

  String _formatDuration(int totalSeconds, VoicePlaybackState? playback) {
    String mmss(int sec) {
      final safe = math.max(0, sec);
      return '${safe ~/ 60}:${(safe % 60).toString().padLeft(2, '0')}';
    }

    final total = playback != null && playback.duration.inSeconds > 0
        ? playback.duration.inSeconds
        : totalSeconds;
    if (playback != null && (playback.playing || playback.position > Duration.zero)) {
      return '${mmss(playback.position.inSeconds)} / ${mmss(total)}';
    }
    return mmss(total);
  }

  void unbind() {
    if (_uri != null) {
      VoiceWaveformCache.instance.unsubscribe(_uri!, _repaint);
      _uri = null;
    }
  }

  void dispose() {
    unbind();
    _duration.dispose();
  }
}
