import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';

import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/painting/text_layout.dart';
import '../../../ui/theme/theme.dart';
import 'voice_draft.dart';

/// 播放进度变化时只重绘波形，不重新生成输入栏。
class ChatVoicePreviewStrip extends StatefulWidget {
  const ChatVoicePreviewStrip({
    required this.draft,
    required this.strings,
    required this.onDelete,
    super.key,
  });

  final ChatVoiceDraft draft;
  final Strings strings;
  final VoidCallback onDelete;

  @override
  State<ChatVoicePreviewStrip> createState() => _ChatVoicePreviewStripState();
}

class _ChatVoicePreviewStripState extends State<ChatVoicePreviewStrip>
    with SingleTickerProviderStateMixin {
  final _stamp = TgTextLayout();
  late final _delete = AnimationController(vsync: this);

  _TimelineHit? _drag;
  bool _wasPlaying = false;

  void _startDrag(_PreviewPainter timeline, Size size, Offset at) {
    final hit = timeline.hit(size, at);
    if (hit == _TimelineHit.badge || hit == null) return;
    _drag = hit;
    _wasPlaying = widget.draft.playing;
    if (_wasPlaying) widget.draft.pause();
  }

  void _updateDrag(Size size, double x) {
    final fraction = _PreviewPainter.fraction(size, x);
    final draft = widget.draft;
    switch (_drag) {
      case _TimelineHit.start:
      case _TimelineHit.end:
        draft.trim(
          start: _drag == _TimelineHit.start,
          fraction: fraction,
          gap: (30 / _PreviewPainter.travel(size)).clamp(0.0, 1.0),
        );
      case _TimelineHit.body:
        draft.hold(fraction);
      case _TimelineHit.badge:
      case null:
        break;
    }
  }

  void _endDrag() {
    final drag = _drag;
    _drag = null;
    final draft = widget.draft;
    if (drag == _TimelineHit.body && draft.scrubbing) {
      final progress = draft.progress;
      draft.hold(null);
      draft.playFrom(progress);
    } else if (_wasPlaying && drag == _TimelineHit.start) {
      draft.playFrom(draft.left);
    } else if (_wasPlaying && drag == _TimelineHit.end) {
      final tail = draft.selection.inMicroseconds;
      final offset = tail <= 0 ? 1.0 : (1500000 / tail).clamp(0.0, 1.0);
      draft.playFrom(draft.right - offset * (draft.right - draft.left));
    }
  }

  void _discard() {
    if (_delete.isAnimating) return;
    if (MediaQuery.disableAnimationsOf(context) || _delete.duration == null) {
      widget.onDelete();
    } else {
      unawaited(_animateDelete());
    }
  }

  Future<void> _animateDelete() async {
    try {
      await _delete.animateTo(.4, duration: Tg.duration).orCancel;
      if (mounted) widget.onDelete();
    } on TickerCanceled {
      // 预览已关闭。
    }
  }

  @override
  void dispose() {
    _delete.dispose();
    _stamp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final draft = widget.draft;
    final timeline =
        _PreviewPainter(draft, _stamp, palette.chat.voiceTimeline, (
          direction: Directionality.of(context),
          scale: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
        ));
    final reduced = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: reduced ? Duration.zero : Tg.duration,
      builder: (_, value, child) => Opacity(opacity: value, child: child),
      child: SizedBox(
        height: 44,
        child: Row(
          children: [
            TgButton(
              label: widget.strings('voiceCancel'),
              padding: EdgeInsets.zero,
              onPressed: _discard,
              child: SizedBox.square(
                dimension: 44,
                child: Center(
                  child: ColorFiltered(
                    colorFilter: ColorFilter.mode(
                      palette.errorText,
                      BlendMode.srcIn,
                    ),
                    child: Lottie.asset(
                      'assets/telegram/chat_audio_record_delete_2.json',
                      controller: _delete,
                      onLoaded: (asset) => _delete.duration = asset.duration,
                      width: 28,
                      height: 28,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Semantics(
                label: widget.strings('voicePreview'),
                button: true,
                onTap: draft.toggle,
                child: LayoutBuilder(
                  builder: (_, bounds) {
                    final size = Size(bounds.maxWidth, 44);
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      dragStartBehavior: DragStartBehavior.down,
                      onTapUp: (event) {
                        switch (timeline.hit(size, event.localPosition)) {
                          case _TimelineHit.badge:
                            draft.toggle();
                          case _TimelineHit.body:
                            draft.playFrom(
                              _PreviewPainter.fraction(
                                size,
                                event.localPosition.dx,
                              ),
                            );
                          default:
                            break;
                        }
                      },
                      onHorizontalDragStart: (event) =>
                          _startDrag(timeline, size, event.localPosition),
                      onHorizontalDragUpdate: (event) =>
                          _updateDrag(size, event.localPosition.dx),
                      onHorizontalDragEnd: (_) => _endDrag(),
                      onHorizontalDragCancel: _endDrag,
                      child: RepaintBoundary(
                        child: CustomPaint(size: size, painter: timeline),
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }
}

enum _TimelineHit { start, end, body, badge }

class _PreviewPainter extends CustomPainter {
  _PreviewPainter(this.draft, this.stamp, this.colors, this.environment)
    : super(repaint: draft);

  final ChatVoiceDraft draft;
  final TgTextLayout stamp;
  final TgVoiceTimelineColors colors;
  final CellEnvironment environment;
  final _paint = Paint();
  final _wave = Path(), _glyph = Path();
  Size? _size;
  static const _inset = 11.33;

  static double travel(Size size) => math.max(1.0, size.width - 2 * _inset);
  static double fraction(Size size, double x) =>
      ((x - _inset) / travel(size)).clamp(0, 1);
  double _x(Size size, double fraction) => _inset + travel(size) * fraction;

  ({Rect rect, bool time}) _badge(Size size) {
    final seconds = math.max(
      1,
      (draft.selection.inMilliseconds / 1000).round(),
    );
    stamp.layout(
      '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
      Tg.text(13, color: colors.handle),
      environment,
      90,
    );
    final left = _x(size, draft.left), right = _x(size, draft.right);
    final time = stamp.width + 30 <= right - left - 8;
    return (
      rect: Rect.fromCenter(
        center: Offset((left + right) / 2, size.height / 2),
        width: time ? stamp.width + 30 : 24,
        height: 20,
      ),
      time: time,
    );
  }

  _TimelineHit? hit(Size size, Offset at) {
    if (_badge(size).rect.inflate(6).contains(at)) return _TimelineHit.badge;
    final left = _x(size, draft.left), right = _x(size, draft.right);
    if (at.dx >= left - 24 && at.dx <= left + 6) return _TimelineHit.start;
    if (at.dx >= right - 6 && at.dx <= right + 24) return _TimelineHit.end;
    if (at.dx > left + 6 && at.dx < right - 6) return _TimelineHit.body;
    return null;
  }

  /// 宽度未变时重用整段波形路径，只改变裁剪区域。
  void _layout(Size size) {
    if (size == _size) return;
    _size = size;
    _wave.reset();
    final count = math.max(0, (size.width - 27) ~/ 3);
    final levels = draft.levels;
    if (count == 0 || levels.isEmpty) return;
    final peak = levels.fold<double>(.25, math.max);
    for (var i = 0; i < count; i++) {
      final start = i * levels.length ~/ count;
      final end = math.max(start + 1, (i + 1) * levels.length ~/ count);
      var value = 0.0;
      for (var j = start; j < end; j++) {
        value = math.max(value, levels[j]);
      }
      final h = 2 + 10 * value / peak;
      final rect = Rect.fromLTWH(14 + i * 3.0, (size.height - h) / 2, 2, h);
      _wave.addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(1)));
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0) return;
    _layout(size);
    final y = size.height / 2;
    final rect = Rect.fromCenter(
      center: Offset(size.width / 2, y),
      width: size.width,
      height: 32,
    );
    final outline = RRect.fromRectAndRadius(rect, const Radius.circular(8));
    final left = _x(size, draft.left), right = _x(size, draft.right);
    final selected = Rect.fromLTRB(left, rect.top, right, rect.bottom);
    canvas.save();
    canvas.clipRRect(outline);
    canvas.drawRect(rect, _paint..color = colors.shade);
    canvas.drawPath(_wave, _paint..color = colors.wave.withValues(alpha: .3));
    canvas.drawRect(selected, _paint..color = colors.fill);
    canvas.save();
    canvas.clipRect(selected);
    canvas.drawPath(_wave, _paint..color = colors.wave);
    if (draft.played) {
      final x = _x(size, draft.progress);
      canvas.clipRect(Rect.fromLTRB(left, rect.top, x, rect.bottom));
      canvas.drawPath(_wave, _paint..color = colors.handle);
    }
    canvas.restore();
    for (final x in [left - 7, right + 5.33]) {
      final handle = Rect.fromLTWH(x, y - 5.33, 1.67, 10.66);
      canvas.drawRRect(
        RRect.fromRectAndRadius(handle, const Radius.circular(1)),
        _paint..color = colors.handle,
      );
    }
    if (!draft.scrubbing) {
      final badge = _badge(size);
      canvas.drawRRect(
        RRect.fromRectAndRadius(badge.rect, const Radius.circular(10)),
        _paint..color = colors.shade,
      );
      final x = badge.time ? badge.rect.left + 12 : badge.rect.center.dx;
      _paint.color = colors.handle;
      if (draft.playing) {
        _paint
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(x - 2, y - 4), Offset(x - 2, y + 4), _paint);
        canvas.drawLine(Offset(x + 2, y - 4), Offset(x + 2, y + 4), _paint);
      } else {
        _glyph
          ..reset()
          ..moveTo(x - 3, y - 5)
          ..lineTo(x + 5, y)
          ..lineTo(x - 3, y + 5)
          ..close();
        canvas.drawPath(_glyph, _paint);
      }
      if (badge.time) {
        stamp.paint(canvas, Offset(badge.rect.left + 22, y - stamp.height / 2));
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PreviewPainter old) =>
      draft != old.draft ||
      colors != old.colors ||
      environment != old.environment;
}
