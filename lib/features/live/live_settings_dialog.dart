import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/motion.dart';
import '../../ui/theme/theme.dart';
import 'live_controller.dart';
import 'live_models.dart';

/// 参照 Telegram `image-4.png` 的通话设置弹窗（已按提示词移除“新参与者禁言”“启用消息”“分享邀请链接”）。
Future<void> showLiveSettingsDialog({
  required BuildContext context,
  required LiveCallController controller,
  required Strings strings,
  required VoidCallback onEndCall,
}) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: strings('liveSettings'),
  barrierColor: const Color(0x88000000),
  transitionDuration: TgMotion.of(context, TgMotion.modal),
  pageBuilder: (_, _, _) => _LiveSettingsDialog(
    controller: controller,
    strings: strings,
    onEndCall: onEndCall,
  ),
  transitionBuilder: (_, anim, _, child) => FadeTransition(
    opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
    child: child,
  ),
);

class _LiveSettingsDialog extends StatefulWidget {
  const _LiveSettingsDialog({
    required this.controller,
    required this.strings,
    required this.onEndCall,
  });

  final LiveCallController controller;
  final Strings strings;
  final VoidCallback onEndCall;

  @override
  State<_LiveSettingsDialog> createState() => _LiveSettingsDialogState();
}

class _LiveSettingsDialogState extends State<_LiveSettingsDialog> {
  final _keyFocus = FocusNode();
  bool _capturingShortcut = false;

  @override
  void dispose() {
    _keyFocus.dispose();
    super.dispose();
  }

  void _update(LiveCallSettings Function(LiveCallSettings) fn) {
    widget.controller.updateSettings(fn(widget.controller.settings));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final screen = MediaQuery.sizeOf(context);
    final width = math.min(368.0, math.max(300.0, screen.width - 36));
    const cardBg = Color(0xff1c2733);
    const primary = Color(0xfff1f5f9);
    const accent = Color(0xff4da6ff);
    const danger = Color(0xffe56b6f);

    return Center(
      child: KeyboardListener(
        focusNode: _keyFocus,
        onKeyEvent: (event) {
          if (!_capturingShortcut || event is! KeyDownEvent) return;
          final label = event.logicalKey.keyLabel.isNotEmpty
              ? event.logicalKey.keyLabel
              : event.logicalKey.debugName ?? 'Space';
          _update(
            (st) => st.copyWith(
              shortcutKey: event.logicalKey,
              shortcutLabel: label,
            ),
          );
          setState(() => _capturingShortcut = false);
        },
        child: AnimatedBuilder(
          animation: widget.controller,
          builder: (_, _) {
            final st = widget.controller.settings;
            final speaker = st.speaker.isEmpty
                ? s('liveDeviceDefault')
                : st.speaker;
            final mic = st.microphone.isEmpty
                ? s('liveDeviceDefault')
                : st.microphone;

            return ConstrainedBox(
              constraints: BoxConstraints(maxWidth: width),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: ColoredBox(
                  color: cardBg,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(22, 18, 22, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          s('liveSettings'),
                          style: Tg.text(
                            17.5,
                            color: primary,
                            weight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 16),
                        _ValueRow(
                          label: s('liveSpeaker'),
                          value: speaker,
                          onTap: () => _update(
                            (cur) => cur.copyWith(
                              speaker: cur.speaker.isEmpty ? 'System Audio' : '',
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        _ValueRow(
                          label: s('liveMicrophone'),
                          value: mic,
                          onTap: () => _update(
                            (cur) => cur.copyWith(
                              microphone: cur.microphone.isEmpty
                                  ? 'System Mic'
                                  : '',
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        _AudioLevelBars(level: widget.controller.audioLevel),
                        const SizedBox(height: 18),
                        _ToggleRow(
                          label: s('liveNoiseSuppression'),
                          value: st.noiseSuppression,
                          onChanged: (v) =>
                              _update((cur) => cur.copyWith(noiseSuppression: v)),
                        ),
                        const SizedBox(height: 14),
                        _ToggleRow(
                          label: s('livePushToTalk'),
                          value: st.pushToTalk,
                          onChanged: (v) =>
                              _update((cur) => cur.copyWith(pushToTalk: v)),
                        ),
                        const SizedBox(height: 12),
                        _ValueRow(
                          label: _capturingShortcut
                              ? s('livePressShortcutPrompt')
                              : s('liveEditShortcut'),
                          value: st.shortcutLabel,
                          onTap: () {
                            setState(() => _capturingShortcut = true);
                            _keyFocus.requestFocus();
                          },
                        ),
                        const SizedBox(height: 16),
                        Text(
                          s('liveReleaseDelay').replaceFirst(
                            '{ms}',
                            '${st.releaseDelayMs}',
                          ),
                          style: Tg.text(13.5, color: primary),
                        ),
                        const SizedBox(height: 10),
                        _DelaySlider(
                          valueMs: st.releaseDelayMs,
                          onChanged: (ms) =>
                              _update((cur) => cur.copyWith(releaseDelayMs: ms)),
                        ),
                        const SizedBox(height: 18),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TgButton(
                            label: s('liveEndVideoChat'),
                            radius: 6,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 6,
                            ),
                            onPressed: () {
                              Navigator.pop(context);
                              widget.onEndCall();
                            },
                            child: Text(
                              s('liveEndVideoChat'),
                              style: Tg.text(
                                14,
                                color: danger,
                                weight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: TgButton(
                              label: s('liveDone'),
                              radius: 8,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 9,
                              ),
                              onPressed: () => Navigator.pop(context),
                              child: Text(
                                s('liveDone'),
                                style: Tg.text(
                                  14,
                                  color: accent,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ValueRow extends StatelessWidget {
  const _ValueRow({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label, value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TgButton(
    label: '$label $value',
    radius: 6,
    padding: const EdgeInsets.symmetric(vertical: 4),
    onPressed: onTap,
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: Tg.text(14, color: const Color(0xfff1f5f9)),
          ),
        ),
        Text(
          value,
          style: Tg.text(13.5, color: const Color(0xff4da6ff), weight: FontWeight.w500),
        ),
      ],
    ),
  );
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => onChanged(!value),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: Tg.text(14, color: const Color(0xfff1f5f9)),
          ),
        ),
        _DarkSwitch(value: value),
      ],
    ),
  );
}

class _DarkSwitch extends StatelessWidget {
  const _DarkSwitch({required this.value});
  final bool value;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 160),
    width: 38,
    height: 20,
    padding: const EdgeInsets.all(2),
    decoration: BoxDecoration(
      color: value ? const Color(0xff2b93e6) : const Color(0xff46586a),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Align(
      alignment: value ? Alignment.centerRight : Alignment.centerLeft,
      child: const DecoratedBox(
        decoration: BoxDecoration(
          color: Color(0xff1c2733),
          shape: BoxShape.circle,
        ),
        child: SizedBox.square(dimension: 16),
      ),
    ),
  );
}

class _AudioLevelBars extends StatelessWidget {
  const _AudioLevelBars({required this.level});
  final double level;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 16,
    child: CustomPaint(painter: _AudioLevelPainter(level)),
  );
}

class _AudioLevelPainter extends CustomPainter {
  const _AudioLevelPainter(this.level);
  final double level;

  @override
  void paint(Canvas canvas, Size size) {
    const count = 36;
    final active = (level.clamp(0.0, 1.0) * count).round();
    final gap = size.width / count;
    final paint = Paint()
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < count; i++) {
      paint.color = i < active
          ? const Color(0xff38a3f1)
          : const Color(0xff2b3c4d);
      final x = i * gap + gap * 0.5;
      canvas.drawLine(Offset(x, 2), Offset(x, size.height - 2), paint);
    }
  }

  @override
  bool shouldRepaint(_AudioLevelPainter old) => old.level != level;
}

class _DelaySlider extends StatelessWidget {
  const _DelaySlider({required this.valueMs, required this.onChanged});

  final int valueMs;
  final ValueChanged<int> onChanged;

  void _seek(double dx, double width) {
    if (width <= 0) return;
    final fraction = (dx / width).clamp(0.0, 1.0);
    onChanged(((fraction * 500) / 10).round() * 10);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, limits) {
      final w = limits.maxWidth;
      final frac = (valueMs / 500.0).clamp(0.0, 1.0);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => _seek(d.localPosition.dx, w),
        onHorizontalDragUpdate: (d) => _seek(d.localPosition.dx, w),
        child: SizedBox(
          height: 24,
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              Positioned(
                left: 0,
                right: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xff526375),
                    borderRadius: BorderRadius.circular(2),
                  ),
                  child: const SizedBox(height: 3),
                ),
              ),
              Positioned(
                left: 0,
                width: math.max(4, w * frac),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xff38a3f1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                  child: const SizedBox(height: 3),
                ),
              ),
              Positioned(
                left: (w - 14) * frac,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color(0xff38a3f1),
                    shape: BoxShape.circle,
                  ),
                  child: SizedBox.square(dimension: 14),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
