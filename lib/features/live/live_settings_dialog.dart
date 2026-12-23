import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/controls/menu.dart';
import '../../ui/motion.dart';
import '../../ui/theme/theme.dart';
import '../messages/voice/desktop_audio.dart';
import 'live_controller.dart';
import 'live_models.dart';

/// 参照 Telegram 通话设置弹窗，接通真实扬声器/麦克风枚举切换、WebRTC 噪音抑制与实时音量电平表。
Future<void> showLiveSettingsDialog({
  required BuildContext context,
  required LiveCallController controller,
  required Strings strings,
  VoidCallback? onEndCall,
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
    this.onEndCall,
  });

  final LiveCallController controller;
  final Strings strings;
  final VoidCallback? onEndCall;

  @override
  State<_LiveSettingsDialog> createState() => _LiveSettingsDialogState();
}

/// 对麦克风原始电平应用人耳对数/幂次灵敏度映射，避免低音量讲话几乎无变化。
double shapeLiveMicLevel(double raw) {
  final clamped = raw.clamp(0.0, 1.0);
  if (clamped <= 0.003) return 0.0;
  return math.pow(((clamped - 0.003) * 3.1).clamp(0.0, 1.0), 0.52).toDouble();
}

class _LiveSettingsDialogState extends State<_LiveSettingsDialog> {
  final _keyFocus = FocusNode();
  bool _capturingShortcut = false;
  Timer? _micProbeTimer;
  bool _desktopMicProbeActive = false;
  double _displayMicLevel = 0.0;

  @override
  void initState() {
    super.initState();
    unawaited(_initDevicesAndProbe());
  }

  Future<void> _initDevicesAndProbe() async {
    await widget.controller.refreshAudioDevices();
    if (!mounted) return;
    await _startMicLevelProbe();
  }

  Future<void> _startMicLevelProbe() async {
    _micProbeTimer?.cancel();
    _micProbeTimer = null;
    if (_desktopMicProbeActive) {
      _desktopMicProbeActive = false;
      await DesktopAudioCapture.cancelCapture();
    }
    if (!mounted) return;

    if (DesktopAudioCapture.supported) {
      var targetId = '';
      final selectedLabel = widget.controller.settings.microphone.trim().toLowerCase();
      if (selectedLabel.isNotEmpty) {
        final winInputs = await DesktopAudioCapture.listInputs();
        for (final item in winInputs) {
          final lower = item.name.toLowerCase();
          if (lower == selectedLabel ||
              lower.contains(selectedLabel) ||
              selectedLabel.contains(lower)) {
            targetId = item.id;
            break;
          }
        }
      }
      if (!mounted) return;
      _desktopMicProbeActive = await DesktopAudioCapture.startCapture(
        deviceId: targetId,
        path: '',
      );
    }
    if (!mounted) return;
    _micProbeTimer = Timer.periodic(const Duration(milliseconds: 45), (_) {
      unawaited(_pollMicLevel());
    });
  }

  Future<void> _pollMicLevel() async {
    if (!mounted) return;
    var raw = 0.0;
    if (_desktopMicProbeActive) {
      raw = await DesktopAudioCapture.getLevel();
    }
    if (!mounted) return;
    final ctrlLevel = widget.controller.audioLevel;
    final shapedNative = shapeLiveMicLevel(raw);
    final target = math.max(shapedNative, ctrlLevel);
    final smoothed = target >= _displayMicLevel
        ? _displayMicLevel + (target - _displayMicLevel) * 0.72
        : _displayMicLevel + (target - _displayMicLevel) * 0.28;
    final next = smoothed < 0.006 ? 0.0 : smoothed.clamp(0.0, 1.0);
    if ((next - _displayMicLevel).abs() > 0.006 || (next == 0 && _displayMicLevel != 0)) {
      setState(() => _displayMicLevel = next);
    }
  }

  @override
  void dispose() {
    _micProbeTimer?.cancel();
    if (_desktopMicProbeActive) {
      _desktopMicProbeActive = false;
      unawaited(DesktopAudioCapture.cancelCapture());
    }
    _keyFocus.dispose();
    super.dispose();
  }

  void _update(LiveCallSettings Function(LiveCallSettings) fn) {
    widget.controller.updateSettings(fn(widget.controller.settings));
  }

  Future<void> _pickSpeaker(BuildContext anchor) async {
    final s = widget.strings;
    final devices = widget.controller.audioOutputs;
    final items = <TgMenuItem>[
      TgMenuItem('__default__', s('liveDeviceDefault'), 'msg_mute'),
      for (final d in devices) TgMenuItem(d.id, d.label, 'msg_mute'),
    ];
    final picked = await showTgMenu(anchor, items, label: s('liveSpeaker'));
    if (!mounted || picked == null) return;
    if (picked == '__default__') {
      await widget.controller.selectSpeaker(null);
      return;
    }
    for (final d in devices) {
      if (d.id == picked) {
        await widget.controller.selectSpeaker(d);
        return;
      }
    }
  }

  Future<void> _pickMicrophone(BuildContext anchor) async {
    final s = widget.strings;
    final devices = widget.controller.audioInputs;
    final items = <TgMenuItem>[
      TgMenuItem('__default__', s('liveDeviceDefault'), 'input_mic'),
      for (final d in devices) TgMenuItem(d.id, d.label, 'input_mic'),
    ];
    final picked = await showTgMenu(anchor, items, label: s('liveMicrophone'));
    if (!mounted || picked == null) return;
    if (picked == '__default__') {
      await widget.controller.selectMicrophone(null);
      await _startMicLevelProbe();
      return;
    }
    for (final d in devices) {
      if (d.id == picked) {
        await widget.controller.selectMicrophone(d);
        await _startMicLevelProbe();
        return;
      }
    }
  }

  Future<void> _pickCamera(BuildContext anchor) async {
    final s = widget.strings;
    final devices = widget.controller.videoInputs;
    final items = <TgMenuItem>[
      TgMenuItem('__default__', s('liveDeviceDefault'), 'msg_videocall'),
      for (final d in devices) TgMenuItem(d.id, d.label, 'msg_videocall'),
    ];
    final picked = await showTgMenu(anchor, items, label: s('liveCameraDevice'));
    if (!mounted || picked == null) return;
    if (picked == '__default__') {
      await widget.controller.selectCamera(null);
      return;
    }
    for (final d in devices) {
      if (d.id == picked) {
        await widget.controller.selectCamera(d);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final screen = MediaQuery.sizeOf(context);
    final width = math.min(368.0, math.max(300.0, screen.width - 36));
    final palette = TgTheme.of(context);
    final isDark = palette.brightness == Brightness.dark;
    final cardBg = palette.panel.surface;
    final primary = palette.primaryText;
    final accent = palette.accentText;
    final danger = palette.errorText;
    final trackOff = isDark ? const Color(0xff334455) : palette.divider;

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
            final cam = st.camera.isEmpty
                ? s('liveDeviceDefault')
                : st.camera;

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
                        Builder(
                          builder: (rowCtx) => _ValueRow(
                            key: const ValueKey('live_settings_speaker'),
                            label: s('liveSpeaker'),
                            value: speaker,
                            onTap: () => unawaited(_pickSpeaker(rowCtx)),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Builder(
                          builder: (rowCtx) => _ValueRow(
                            key: const ValueKey('live_settings_microphone'),
                            label: s('liveMicrophone'),
                            value: mic,
                            onTap: () => unawaited(_pickMicrophone(rowCtx)),
                          ),
                        ),
                        const SizedBox(height: 14),
                        _AudioLevelBars(
                          level: math.max(_displayMicLevel, widget.controller.audioLevel),
                          accent: accent,
                          inactive: trackOff,
                        ),
                        const SizedBox(height: 16),
                        Builder(
                          builder: (rowCtx) => _ValueRow(
                            key: const ValueKey('live_settings_camera'),
                            label: s('liveCameraDevice'),
                            value: cam,
                            onTap: () => unawaited(_pickCamera(rowCtx)),
                          ),
                        ),
                        const SizedBox(height: 18),
                        _ToggleRow(
                          key: const ValueKey('live_settings_noise'),
                          label: s('liveNoiseSuppression'),
                          value: st.noiseSuppression,
                          onChanged: (v) =>
                              unawaited(widget.controller.setNoiseSuppression(v)),
                        ),
                        const SizedBox(height: 14),
                        _ToggleRow(
                          key: const ValueKey('live_settings_ptt'),
                          label: s('livePushToTalk'),
                          value: st.pushToTalk,
                          onChanged: (v) =>
                              _update((cur) => cur.copyWith(pushToTalk: v)),
                        ),
                        AnimatedSize(
                          duration: TgMotion.of(context, TgMotion.control),
                          curve: TgMotion.desktopEaseOut,
                          alignment: Alignment.topCenter,
                          child: st.pushToTalk
                              ? Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    const SizedBox(height: 12),
                                    _ValueRow(
                                      key: const ValueKey('live_settings_ptt_shortcut'),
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
                                      accent: accent,
                                      trackOff: trackOff,
                                      onChanged: (ms) => _update(
                                        (cur) => cur.copyWith(releaseDelayMs: ms),
                                      ),
                                    ),
                                  ],
                                )
                              : const SizedBox.shrink(),
                        ),
                        const SizedBox(height: 18),
                        if (widget.controller.isRoomOwner && widget.onEndCall != null)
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
                                widget.onEndCall?.call();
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
    super.key,
  });

  final String label, value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: Tg.text(14, color: TgTheme.of(context).primaryText),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: Tg.text(
              14,
              color: const Color(0xff4da6ff),
              weight: FontWeight.w500,
            ),
          ),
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
    super.key,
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
            style: Tg.text(14, color: TgTheme.of(context).primaryText),
          ),
        ),
        const SizedBox(width: 12),
        AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: 40,
          height: 22,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: value ? TgTheme.of(context).accentText : (TgTheme.of(context).brightness == Brightness.dark ? const Color(0xff384858) : TgTheme.of(context).divider),
            borderRadius: BorderRadius.circular(11),
          ),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              color: Color(0xffffffff),
              shape: BoxShape.circle,
            ),
            child: SizedBox.square(dimension: 18),
          ),
        ),
      ],
    ),
  );
}

class _AudioLevelBars extends StatelessWidget {
  const _AudioLevelBars({required this.level, required this.accent, required this.inactive});
  final double level;
  final Color accent;
  final Color inactive;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 18,
    child: CustomPaint(
      painter: _AudioBarsPainter(level, accent, inactive),
      size: const Size(double.infinity, 18),
    ),
  );
}

class _AudioBarsPainter extends CustomPainter {
  const _AudioBarsPainter(this.level, this.accent, this.inactive);
  final double level;
  final Color accent;
  final Color inactive;

  @override
  void paint(Canvas canvas, Size size) {
    const count = 24;
    final gap = 3.0;
    final barW = (size.width - gap * (count - 1)) / count;
    final exact = level.clamp(0.0, 1.0) * count;
    final fullCount = exact.floor();
    final frac = exact - fullCount;
    for (var i = 0; i < count; i++) {
      final Color barColor;
      if (i < fullCount) {
        barColor = accent;
      } else if (i == fullCount && frac > 0.08) {
        barColor = Color.lerp(inactive, accent, frac) ?? accent;
      } else {
        barColor = inactive;
      }
      final paint = Paint()
        ..color = barColor
        ..isAntiAlias = true;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(i * (barW + gap), 4, barW, size.height - 8),
        const Radius.circular(2),
      );
      canvas.drawRRect(rect, paint);
    }
  }

  @override
  bool shouldRepaint(_AudioBarsPainter old) => (old.level - level).abs() > 0.004;
}

class _DelaySlider extends StatelessWidget {
  const _DelaySlider({required this.valueMs, required this.accent, required this.trackOff, required this.onChanged});
  final int valueMs;
  final Color accent;
  final Color trackOff;
  final ValueChanged<int> onChanged;

  static const _maxMs = 400;

  void _updateAt(double dx, double width) {
    if (width <= 0) return;
    final ratio = (dx / width).clamp(0.0, 1.0);
    onChanged((ratio * _maxMs / 10).round() * 10);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, constraints) {
      final w = constraints.maxWidth;
      final ratio = (valueMs / _maxMs).clamp(0.0, 1.0);
      final thumbX = (w - 16) * ratio;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => _updateAt(d.localPosition.dx, w),
        onHorizontalDragUpdate: (d) => _updateAt(d.localPosition.dx, w),
        child: SizedBox(
          height: 24,
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              Positioned.fill(
                child: Align(
                  alignment: Alignment.center,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: SizedBox(
                      height: 4,
                      child: Row(
                        children: [
                          Expanded(
                            flex: math.max(1, (ratio * 1000).round()),
                            child: ColoredBox(color: accent),
                          ),
                          Expanded(
                            flex: math.max(1, ((1 - ratio) * 1000).round()),
                            child: ColoredBox(color: trackOff),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: thumbX,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                  child: const SizedBox.square(dimension: 16),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
