import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../app/controller.dart';
import '../../l10n/strings.dart';
import '../../ui/controls/selection_marks.dart';
import '../../ui/theme/theme.dart';
import '../messages/voice/desktop_audio.dart';
import 'card.dart';
import 'row.dart';

/// 桌面端麦克风输入设备选择与实时电平预览卡片，遵循 Telegram Desktop 音频设置样式。
class AudioInputSettingsSection extends StatefulWidget {
  const AudioInputSettingsSection({
    required this.app,
    required this.strings,
    super.key,
  });

  final AppController app;
  final Strings strings;

  @override
  State<AudioInputSettingsSection> createState() =>
      _AudioInputSettingsSectionState();
}

class _AudioInputSettingsSectionState extends State<AudioInputSettingsSection> {
  List<DesktopAudioInput> _devices = const [];
  bool _loading = true;
  bool _monitoring = false;
  double _level = 0;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    unawaited(_loadAndMonitor());
  }

  Future<void> _loadAndMonitor() async {
    final list = await DesktopAudioCapture.listInputs();
    if (!mounted) return;
    setState(() {
      _devices = list;
      _loading = false;
    });
    if (list.isNotEmpty) {
      await _startMonitor(widget.app.preferences.preferredMicId);
    }
  }

  Future<void> _startMonitor(String deviceId) async {
    _pollTimer?.cancel();
    final ok = await DesktopAudioCapture.startCapture(
      deviceId: deviceId,
      path: '',
    );
    if (!mounted) {
      if (ok) unawaited(DesktopAudioCapture.cancelCapture());
      return;
    }
    setState(() {
      _monitoring = ok;
      if (!ok) _level = 0;
    });
    if (!ok) return;
    _pollTimer = Timer.periodic(const Duration(milliseconds: 50), (_) async {
      final lv = await DesktopAudioCapture.getLevel();
      if (mounted && _monitoring) {
        setState(() => _level = lv);
      }
    });
  }

  Future<void> _selectDevice(String deviceId) async {
    await widget.app.updatePreferences(preferredMicId: deviceId);
    if (mounted) {
      await _startMonitor(deviceId);
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    if (_monitoring) {
      unawaited(DesktopAudioCapture.cancelCapture());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    final selectedId = widget.app.preferences.preferredMicId;
    return SettingsSectionCard(
      header: s('audioInputSection'),
      dividerIndent: 52,
      children: [
        if (_loading)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Text(
              s('loading'),
              style: Tg.text(13.5, color: palette.secondaryText),
            ),
          )
        else if (_devices.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Text(
              s('microphoneNotFound'),
              style: Tg.text(13.5, color: palette.secondaryText),
            ),
          )
        else ...[
          SettingsRow(
            leading: TgRadioMark(selected: selectedId.isEmpty),
            title: s('systemDefaultMic'),
            onTap: () => _selectDevice(''),
          ),
          for (final dev in _devices)
            SettingsRow(
              leading: TgRadioMark(selected: selectedId == dev.id),
              title: dev.name,
              onTap: () => _selectDevice(dev.id),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      s('microphoneLevel'),
                      style: Tg.text(13, color: palette.secondaryText),
                    ),
                    const Spacer(),
                    Text(
                      '${(_level * 100).round()}%',
                      style: Tg.text(12.5, color: palette.accentText),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 8,
                  child: CustomPaint(
                    painter: _MicLevelBarPainter(
                      level: _level,
                      track: palette.divider,
                      fill: palette.accentText,
                      peak: const Color(0xff38b068),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _MicLevelBarPainter extends CustomPainter {
  const _MicLevelBarPainter({
    required this.level,
    required this.track,
    required this.fill,
    required this.peak,
  });

  final double level;
  final Color track;
  final Color fill;
  final Color peak;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, r),
      Paint()
        ..isAntiAlias = true
        ..color = track,
    );
    final w = (size.width * level.clamp(0.0, 1.0)).clamp(0.0, size.width);
    if (w > 1) {
      final activeColor = level > 0.72 ? peak : fill;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, size.height), r),
        Paint()
          ..isAntiAlias = true
          ..color = activeColor,
      );
    }
  }

  @override
  bool shouldRepaint(_MicLevelBarPainter old) =>
      old.level != level || old.fill != fill || old.track != track;
}
