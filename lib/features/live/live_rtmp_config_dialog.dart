import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/controls/switch_mark.dart';
import '../../ui/motion.dart';
import '../../ui/theme/theme.dart';
import '../../ui/toast.dart';
import 'live_controller.dart';

/// 弹出 RTMP 服务地址、推流密钥、本地静音推流与 FFmpeg 性能加速配置窗口。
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
  late final TextEditingController _threads;
  late final TextEditingController _ffmpegPath;
  final _fIp = FocusNode(),
      _fPort = FocusNode(),
      _fBitrate = FocusNode(),
      _fKey = FocusNode(),
      _fBuffer = FocusNode(),
      _fThreads = FocusNode(),
      _fFfmpeg = FocusNode();

  late String _hwaccel;
  late bool _lowLatency;
  late bool _localAudioMute;
  late int _maxFps;
  late String _scalePreset;
  List<String> _detectedHwaccels = const [];
  String _engineSummary = '';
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
    _threads = TextEditingController(text: '${st.decodeThreads}');
    _ffmpegPath = TextEditingController(text: st.ffmpegPath);
    _hwaccel = st.hwaccel;
    _lowLatency = st.lowLatency;
    _localAudioMute = st.localAudioMute;
    _maxFps = st.maxFps;
    _scalePreset = st.scalePreset;
    unawaited(_loadCapabilities());
  }

  Future<void> _loadCapabilities() async {
    final res = await widget.controller.getMediaCapabilities(
      ffmpegPath: _ffmpegPath.text.trim(),
    );
    if (!mounted || res.isEmpty) return;
    final ff = res['ffmpeg'];
    final mpv = res['mpv'];
    final hwList = <String>[];
    final parts = <String>[];
    if (ff is Map) {
      final avail = ff['available'] == true;
      if (avail) {
        final rawHw = ff['hwaccels'];
        if (rawHw is List) {
          for (final item in rawHw) {
            final s = item.toString().trim();
            if (s.isNotEmpty) hwList.add(s);
          }
        }
        parts.add(
          hwList.isEmpty ? 'FFmpeg' : 'FFmpeg (${hwList.take(3).join('/')})',
        );
      } else {
        parts.add('FFmpeg 未找到');
      }
    }
    if (mpv is Map && mpv['available'] == true) {
      final api = (mpv['apiVersion'] as String?) ?? '';
      parts.add(api.isEmpty ? 'libmpv' : 'libmpv $api');
    }
    setState(() {
      _detectedHwaccels = hwList;
      _engineSummary = parts.join('  ');
    });
  }

  @override
  void dispose() {
    _ip.dispose();
    _port.dispose();
    _bitrate.dispose();
    _key.dispose();
    _bufferMs.dispose();
    _threads.dispose();
    _ffmpegPath.dispose();
    _fIp.dispose();
    _fPort.dispose();
    _fBitrate.dispose();
    _fKey.dispose();
    _fBuffer.dispose();
    _fThreads.dispose();
    _fFfmpeg.dispose();
    super.dispose();
  }

  Future<void> _save({bool randomKey = false}) async {
    if (_saving) return;
    final parsedPort = int.tryParse(_port.text.trim()) ?? 0;
    final parsedBitrate = int.tryParse(_bitrate.text.trim()) ?? 2500;
    final parsedBuffer = int.tryParse(_bufferMs.text.trim()) ?? 0;
    final parsedThreads = int.tryParse(_threads.text.trim()) ?? 0;
    setState(() {
      _saving = true;
      _error = null;
    });
    final err = await widget.controller.configureRtmp(
      bindIp: _ip.text.trim(),
      port: parsedPort.clamp(0, 65535),
      bitrateKbps: parsedBitrate.clamp(300, 20000),
      streamKey: randomKey ? null : _key.text.trim(),
      regenerateKey: randomKey,
      hwaccel: _hwaccel,
      decodeThreads: parsedThreads.clamp(0, 16),
      lowLatency: _lowLatency,
      bufferMs: parsedBuffer.clamp(0, 1000),
      maxFps: _maxFps,
      scalePreset: _scalePreset,
      ffmpegPath: _ffmpegPath.text.trim(),
      localAudioMute: _localAudioMute,
    );
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _saving = false;
        _error = err;
      });
      return;
    }
    final notice = widget.controller.rtmpStatus.portNotice;
    if (widget.controller.rtmpStatus.portAdjusted && notice.isNotEmpty) {
      showTgToast(context, notice);
    }
    if (randomKey) {
      setState(() {
        _saving = false;
        _key.text = widget.controller.currentRtmpRoom?.streamKey ?? '';
      });
    } else {
      Navigator.pop(context);
    }
  }

  Widget _field(
    String label,
    TextEditingController ctrl,
    FocusNode focus, {
    Widget? trailing,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Tg.text(12.5, color: TgTheme.of(context).secondaryText)),
      const SizedBox(height: 6),
      DecoratedBox(
        decoration: BoxDecoration(
          color: TgTheme.of(context).groupedSurface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: TgTheme.of(context).divider),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: EditableText(
                  controller: ctrl,
                  focusNode: focus,
                  style: Tg.text(14, color: TgTheme.of(context).primaryText),
                  cursorColor: TgTheme.of(context).accentText,
                  backgroundCursorColor: TgTheme.of(context).secondaryText,
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    ],
  );

  Widget _toggleRow(String label, bool value, ValueChanged<bool> onChanged) {
    final palette = TgTheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.groupedSurface,
        borderRadius: BorderRadius.circular(8),
      ),
      child: TgButton(
        label: label,
        radius: 8,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        onPressed: () => onChanged(!value),
        child: Row(
          children: [
            Expanded(
              child: Text(label, style: Tg.text(13.5, color: palette.primaryText)),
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
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (value, title) in options)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: selected == value
                      ? palette.accentText.withValues(alpha: 0.16)
                      : palette.groupedSurface,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: TgButton(
                  label: title,
                  radius: 7,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  onPressed: () => onSelect(value),
                  child: Text(
                    title,
                    style: Tg.text(
                      12.5,
                      color: selected == value
                          ? palette.accentText
                          : palette.primaryText,
                      weight: selected == value
                          ? FontWeight.w600
                          : FontWeight.w400,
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
    final hwOptions = <(String, String)>[
      ('auto', s('liveRtmpHwAuto')),
      ('none', s('liveRtmpHwNone')),
      for (final h in _detectedHwaccels)
        if (const {
          'd3d11va',
          'cuda',
          'qsv',
          'dxva2',
          'videotoolbox',
          'vaapi',
        }.contains(h.toLowerCase()))
          (h.toLowerCase(), h.toUpperCase()),
    ];

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: math.min(420.0, math.max(304.0, screen.width - 32)),
          maxHeight: screen.height * 0.86,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: ColoredBox(
            color: palette.panel.surface,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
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
                      if (_engineSummary.isNotEmpty)
                        Text(
                          _engineSummary,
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
                          const SizedBox(height: 10),
                          _toggleRow(
                            s('liveRtmpLowLatency'),
                            _lowLatency,
                            (v) => setState(() => _lowLatency = v),
                          ),
                          const SizedBox(height: 10),
                          _choiceRow<String>(
                            label: s('liveRtmpHwAccel'),
                            selected: _hwaccel,
                            options: hwOptions,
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
                          const SizedBox(height: 10),
                          _field(s('liveRtmpThreads'), _threads, _fThreads),
                          const SizedBox(height: 10),
                          _field(s('liveRtmpFfmpegPath'), _ffmpegPath, _fFfmpeg),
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
      ),
    );
  }
}
