import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/painting/text_layout.dart';
import '../../ui/theme.dart';
import 'voice_draft.dart';

/// 播放进度只重绘波形，不再构建输入栏。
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
    final seconds = draft.duration.inSeconds;
    final stamp =
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    _stamp.layout(stamp, Tg.text(13, color: palette.chat.composer.send), (
      direction: Directionality.of(context),
      scale: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    ), 90);
    final badgeWidth = _stamp.width + 30;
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
                label: '${widget.strings('voicePreview')} $stamp',
                button: true,
                onTap: draft.toggle,
                child: LayoutBuilder(
                  builder: (_, bounds) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTapUp: (event) {
                      final x = event.localPosition.dx;
                      if ((x - bounds.maxWidth / 2).abs() <=
                          badgeWidth / 2 + 6) {
                        draft.toggle();
                      } else {
                        draft.seek((x / bounds.maxWidth).clamp(0, 1));
                      }
                    },
                    child: RepaintBoundary(
                      child: CustomPaint(
                        size: const Size(double.infinity, 44),
                        painter: _PreviewPainter(
                          draft,
                          _stamp,
                          palette.chat.composer.send,
                          palette.surface,
                        ),
                      ),
                    ),
                  ),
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

class _PreviewPainter extends CustomPainter {
  _PreviewPainter(this.draft, this.stamp, this.ink, this.surface)
    : super(repaint: draft);

  final ChatVoiceDraft draft;
  final TgTextLayout stamp;
  final Color ink, surface;
  final _paint = Paint();
  final _glyph = Path();
  Size? _size;
  List<double> _bars = const [];

  /// 每条线保留对应区间的实测峰值；尺寸未变化时直接重用。
  void _layout(Size size) {
    if (size == _size) return;
    _size = size;
    final count = math.max(0, (size.width - 16) ~/ 3);
    final levels = draft.levels;
    if (count == 0 || levels.isEmpty) {
      _bars = const [];
      return;
    }
    final peak = levels.fold<double>(.25, math.max);
    _bars = List.generate(count, (i) {
      final start = i * levels.length ~/ count;
      final end = math.max(start + 1, (i + 1) * levels.length ~/ count);
      var value = 0.0;
      for (var j = start; j < end; j++) {
        value = math.max(value, levels[j]);
      }
      return 2 + 20 * value / peak;
    }, growable: false);
  }

  @override
  void paint(Canvas canvas, Size size) {
    _layout(size);
    final center = size.center(Offset.zero);
    final rect = Rect.fromCenter(center: center, width: size.width, height: 32);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(16)),
      _paint..color = ink.withValues(alpha: .18),
    );
    _paint
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final played = draft.progress * _bars.length;
    for (var i = 0; i < _bars.length; i++) {
      final x = 8.0 + 3 * i;
      final h = _bars[i] / 2;
      canvas.drawLine(
        Offset(x, center.dy - h),
        Offset(x, center.dy + h),
        _paint..color = ink.withValues(alpha: i < played ? 1 : .5),
      );
    }
    final badge = Rect.fromCenter(
      center: center,
      width: stamp.width + 30,
      height: 20,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(badge, const Radius.circular(10)),
      _paint..color = surface,
    );
    final x = badge.left + 12, y = center.dy;
    _paint.color = ink;
    if (draft.playing) {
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
    stamp.paint(canvas, Offset(badge.left + 23, y - stamp.height / 2));
  }

  @override
  bool shouldRepaint(_PreviewPainter old) => true;
}
