import 'dart:async';
import 'dart:math' as math;
import '../../ui/controls/editable_text.dart';

import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/controls/switch_mark.dart';
import '../../ui/motion.dart';
import '../../ui/platform.dart';
import '../../ui/theme/theme.dart';
import '../../ui/toast.dart';
import 'live_controller.dart';

/// 弹出 RTMP 服务地址、推流密钥、本地静音推流与硬件解码配置窗口（桌面弹窗 / 移动端底部面板）。
Future<void> showRtmpConfigSubDialog({
  required BuildContext context,
  required LiveCallController controller,
  required Strings strings,
}) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: strings('liveRtmpConfig'),
  barrierColor: const Color(0x99000000),
  transitionDuration: TgMotion.of(context, TgMotion.modal),
  pageBuilder: (_, _, _) =>
      _RtmpConfigSubDialog(controller: controller, strings: strings),
);

class _RtmpConfigSubDialog extends StatefulWidget {
  const _RtmpConfigSubDialog({
    required this.controller,
    required this.strings,
  });

  final LiveCallController controller;
  final Strings strings;

  @override
  State<_RtmpConfigSubDialog> createState() => _RtmpConfigSubDialogState();
}

class _RtmpConfigSubDialogState extends State<_RtmpConfigSubDialog> {
  late final TextEditingController _ip;
  late final TextEditingController _port;
  late final TextEditingController _bitrate;
  late final TextEditingController _key;
  late final TextEditingController _bufferMs;
  final _fIp = FocusNode(),
      _fPort = FocusNode(),
      _fBitrate = FocusNode(),
      _fKey = FocusNode(),
      _fBuffer = FocusNode();

  late String _hwaccel;
  late bool _lowLatency;
  late bool _localAudioMute;
  late int _maxFps;
  late String _scalePreset;
  String _hwSummary = '';
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final st = widget.controller.rtmpStatus;
    final room = widget.controller.currentRtmpRoom;
    _ip = TextEditingController(text: st.bindIp);
    _port = TextEditingController(text: '${st.requestedPort}');
    _bitrate = TextEditingController(text: '${st.bitrateKbps}');
    _key = TextEditingController(text: room?.streamKey ?? '');
    _bufferMs = TextEditingController(text: '${st.bufferMs}');
    _hwaccel = st.hwaccel;
    _lowLatency = st.lowLatency;
    _localAudioMute = st.localAudioMute;
    _maxFps = st.maxFps;
    _scalePreset = st.scalePreset;
    unawaited(_loadCapabilities());
  }

  Future<void> _loadCapabilities() async {
    final res = await widget.controller.getMediaCapabilities();
    if (!mounted || res.isEmpty) return;
    final hw = (res['hwDecoder'] as String?)?.trim() ?? '';
    if (hw.isNotEmpty) {
      setState(() => _hwSummary = hw);
    }
  }

  @override
  void dispose() {
    _ip.dispose();
    _port.dispose();
    _bitrate.dispose();
    _key.dispose();
    _bufferMs.dispose();
    _fIp.dispose();
    _fPort.dispose();
    _fBitrate.dispose();
    _fKey.dispose();
    _fBuffer.dispose();
    super.dispose();
  }

  Future<void> _save({bool randomKey = false}) async {
    if (_saving) return;
    final parsedPort = int.tryParse(_port.text.trim()) ?? 0;
    final parsedBitrate = int.tryParse(_bitrate.text.trim()) ?? 2500;
    final parsedBuffer = int.tryParse(_bufferMs.text.trim()) ?? 0;
    setState(() {
      _saving = true;
      _error = null;
    });
    final err = await widget.controller.configureRtmp(
      bindIp: _ip.text.trim(),
      port: parsedPort,
      bitrateKbps: parsedBitrate,
      streamKey: randomKey ? null : _key.text.trim(),
      regenerateKey: randomKey,
      hwaccel: _hwaccel,
      lowLatency: _lowLatency,
      bufferMs: parsedBuffer.clamp(0, 1000),
      maxFps: _maxFps,
      scalePreset: _scalePreset,
      localAudioMute: _localAudioMute,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    final notice = widget.controller.rtmpStatus.portNotice;
    if (widget.controller.rtmpStatus.portAdjusted && notice.isNotEmpty) {
      showTgToast(context, notice);
    }
    if (randomKey) {
      final newKey = widget.controller.currentRtmpRoom?.streamKey ?? '';
      _key.text = newKey;
      setState(() {});
      return;
    }
    Navigator.pop(context);
  }

  Widget _field(
    String label,
    TextEditingController ctrl,
    FocusNode focus, {
    Widget? trailing,
  }) {
    final palette = TgTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: Tg.text(12.5, color: palette.secondaryText),
              ),
            ),
            ?trailing,
          ],
        ),
        const SizedBox(height: 5),
        DecoratedBox(
          decoration: BoxDecoration(
            color: palette.groupedSurface,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: TgEditableText(
              controller: ctrl,
              focusNode: focus,
              style: Tg.text(14, color: palette.primaryText),
              cursorColor: palette.accentText,
              backgroundCursorColor: palette.groupedSurface,
            ),
          ),
        ),
      ],
    );
  }

  Widget _toggleRow(String label, bool value, ValueChanged<bool> onChanged) {
    final palette = TgTheme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: Tg.text(13.5, color: palette.primaryText),
              ),
            ),
            const SizedBox(width: 10),
            TgSwitchMark(checked: value),
          ],
        ),
      ),
    );
  }

  Widget _choiceRow<T>({
    required String label,
    required T selected,
    required List<(T, String)> options,
    required ValueChanged<T> onSelect,
  }) {
    final palette = TgTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Tg.text(12.5, color: palette.secondaryText)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final (value, text) in options)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: selected == value
                      ? palette.accentText
                      : palette.groupedSurface,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: TgButton(
                  label: text,
                  radius: 6,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  onPressed: () => onSelect(value),
                  child: Text(
                    text,
                    style: Tg.text(
                      12.5,
                      color: selected == value
                          ? const Color(0xffffffff)
                          : palette.primaryText,
                      weight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    final screen = MediaQuery.sizeOf(context);
    final desktop = tgIsDesktopLayout(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final viewInset = MediaQuery.viewInsetsOf(context).bottom;

    final content = ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: desktop
            ? math.min(420.0, math.max(304.0, screen.width - 32))
            : screen.width,
        maxHeight: screen.height * 0.86,
      ),
      child: ClipRRect(
        borderRadius: desktop
            ? BorderRadius.circular(12)
            : const BorderRadius.vertical(top: Radius.circular(16)),
        child: ColoredBox(
          color: palette.panel.surface,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              desktop ? 18 : 12,
              20,
              desktop ? 14 : 14 + bottomInset,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!desktop)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: palette.secondaryText.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(2),
                        ),
                        child: const SizedBox(width: 36, height: 4),
                      ),
                    ),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        s('liveRtmpConfig'),
                        style: Tg.text(
                          17,
                          color: palette.primaryText,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (_hwSummary.isNotEmpty)
                      Text(
                        _hwSummary,
                        style: Tg.text(11.5, color: palette.secondaryText),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _field(s('liveRtmpBindIp'), _ip, _fIp),
                        const SizedBox(height: 10),
                        _field(s('liveRtmpPort'), _port, _fPort),
                        const SizedBox(height: 10),
                        _field(s('liveRtmpBitrate'), _bitrate, _fBitrate),
                        const SizedBox(height: 10),
                        _field(
                          s('liveRtmpKeyLabel'),
                          _key,
                          _fKey,
                          trailing: TgButton(
                            label: s('liveRtmpRandomKey'),
                            radius: 6,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            onPressed: () => _save(randomKey: true),
                            child: Text(
                              s('liveRtmpRandomKey'),
                              style: Tg.text(
                                12,
                                color: palette.accentText,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        _toggleRow(
                          s('liveRtmpLocalMute'),
                          _localAudioMute,
                          (v) => setState(() => _localAudioMute = v),
                        ),
                        const SizedBox(height: 8),
                        _toggleRow(
                          s('liveRtmpLowLatency'),
                          _lowLatency,
                          (v) => setState(() => _lowLatency = v),
                        ),
                        const SizedBox(height: 10),
                        _choiceRow<String>(
                          label: s('liveRtmpHwAccel'),
                          selected: _hwaccel,
                          options: [
                            ('auto', s('liveRtmpHwAuto')),
                            ('none', s('liveRtmpHwNone')),
                          ],
                          onSelect: (v) => setState(() => _hwaccel = v),
                        ),
                        const SizedBox(height: 10),
                        _choiceRow<String>(
                          label: s('liveRtmpScalePreset'),
                          selected: _scalePreset,
                          options: [
                            ('source', s('liveRtmpScaleSource')),
                            ('1080p', '1080p'),
                            ('720p', '720p'),
                          ],
                          onSelect: (v) => setState(() => _scalePreset = v),
                        ),
                        const SizedBox(height: 10),
                        _choiceRow<int>(
                          label: s('liveRtmpMaxFps'),
                          selected: _maxFps,
                          options: [
                            (0, s('liveRtmpFpsSource')),
                            (30, '30 FPS'),
                            (60, '60 FPS'),
                          ],
                          onSelect: (v) => setState(() => _maxFps = v),
                        ),
                        const SizedBox(height: 10),
                        _field(s('liveRtmpBufferMs'), _bufferMs, _fBuffer),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final preset in const [0, 80, 200, 400])
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: palette.groupedSurface,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: TgButton(
                                  label: '${preset}ms',
                                  radius: 6,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  onPressed: () =>
                                      setState(() => _bufferMs.text = '$preset'),
                                  child: Text(
                                    '${preset}ms',
                                    style: Tg.text(
                                      12,
                                      color: palette.secondaryText,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                if (_error case final err?) ...[
                  const SizedBox(height: 8),
                  Text(err, style: Tg.text(12.5, color: palette.errorText)),
                ],
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TgButton(
                      label: s('cancel'),
                      radius: 6,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      onPressed: () => Navigator.pop(context),
                      child: Text(
                        s('cancel'),
                        style: Tg.text(
                          14,
                          color: palette.accentText,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    TgButton(
                      key: const ValueKey('rtmp_config_save'),
                      label: s('save'),
                      radius: 6,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      onPressed: _saving ? null : () => _save(),
                      child: Text(
                        s('save'),
                        style: Tg.text(
                          14,
                          color: palette.accentText,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return Padding(
      padding: EdgeInsets.only(bottom: viewInset),
      child: desktop
          ? Center(child: content)
          : Align(alignment: Alignment.bottomCenter, child: content),
    );
  }
}
