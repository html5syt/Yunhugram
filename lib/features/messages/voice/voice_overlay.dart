import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/theme/theme.dart';
import 'voice_recording.dart';
import 'voice_segments.dart';

/// 录音期间锚定在麦克风键上方的动态波纹圆钮与暂停/继续控制浮层。
class VoiceRecordOverlay extends StatelessWidget {
  const VoiceRecordOverlay({
    required this.link,
    required this.palette,
    required this.strings,
    required this.recording,
    required this.hasDraft,
    required this.reducedMotion,
    required this.onPauseControl,
    super.key,
  });

  final LayerLink link;
  final TgPalette palette;
  final Strings strings;
  final ChatVoiceRecording recording;
  final bool hasDraft;
  final bool reducedMotion;
  final VoidCallback onPauseControl;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      if (!hasDraft) _recordCircle(),
      if (recording.locked && ChatVoiceSegments.canPreview)
        Positioned(
          width: 44,
          height: 44,
          left: 0,
          top: 0,
          child: CompositedTransformFollower(
            link: link,
            showWhenUnlinked: false,
            targetAnchor: Alignment.center,
            followerAnchor: Alignment.center,
            offset: const Offset(0, -96),
            child: TgButton(
              label: strings(
                hasDraft
                    ? 'voiceResume'
                    : ChatVoiceSegments.isWindows
                    ? 'voiceStopRecording'
                    : 'voicePause',
              ),
              padding: EdgeInsets.zero,
              onPressed: onPauseControl,
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: palette.surface,
                    shape: BoxShape.circle,
                  ),
                  child: SizedBox.square(
                    dimension: 36,
                    child: Center(
                      child: !hasDraft
                          ? CustomPaint(
                              size: const Size.square(16),
                              painter: _ListenGlyph(
                                palette.chat.composer.send,
                                stop: ChatVoiceSegments.isWindows,
                              ),
                            )
                          : TgIcon(
                              'input_mic',
                              size: 20,
                              color: palette.chat.composer.send,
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

  Widget _recordCircle() => Positioned(
    width: ChatVoiceCirclePainter.diameter,
    height: 310,
    left: 0,
    top: 0,
    child: CompositedTransformFollower(
      link: link,
      showWhenUnlinked: false,
      targetAnchor: Alignment.center,
      followerAnchor: Alignment.center,
      child: IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: ChatVoiceCirclePainter(
              recording,
              palette.chat.composer.send,
              palette.surface,
              palette.chat.composer.hint,
              reducedMotion,
            ),
            child: Center(
              child: recording.locked
                  ? Image.asset(
                      'assets/telegram/input_send.png',
                      width: 24,
                      height: 24,
                      color: Tg.background,
                      excludeFromSemantics: true,
                    )
                  : TgIcon('input_mic_pressed', color: Tg.background),
            ),
          ),
        ),
      ),
    ),
  );
}

class _ListenGlyph extends CustomPainter {
  const _ListenGlyph(this.color, {required this.stop});

  final Color color;
  final bool stop;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    if (stop) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: size.center(Offset.zero),
            width: 12,
            height: 12,
          ),
          const Radius.circular(2),
        ),
        paint,
      );
      return;
    }
    for (final x in [3.0, 10.0]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, 2, 3, 12),
          const Radius.circular(1),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_ListenGlyph old) =>
      color != old.color || stop != old.stop;
}
