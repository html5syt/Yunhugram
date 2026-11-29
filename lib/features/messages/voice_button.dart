import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../l10n/strings.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme.dart';

/// 按住录音，松开发送，向前拖动取消。也可点击开始，再点击发送。
class ChatVoiceButton extends StatefulWidget {
  const ChatVoiceButton({
    required this.strings,
    required this.onSend,
    super.key,
  });

  final Strings strings;
  final Future<void> Function(String path, int seconds) onSend;

  @override
  State<ChatVoiceButton> createState() => _ChatVoiceButtonState();
}

class _ChatVoiceButtonState extends State<ChatVoiceButton>
    with WidgetsBindingObserver {
  AudioRecorder? _recorder;
  Directory? _directory;
  Future<void>? _task;
  final _clock = Stopwatch();
  Timer? _limit;
  bool _holding = false, _cancelled = false;
  bool get _active => _clock.isRunning;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _active) _finish(send: false);
  }

  Future<void> _start() async {
    final recorder = _recorder ??= AudioRecorder();
    try {
      if (!await recorder.hasPermission()) {
        _notice('voicePermission');
        return;
      }
      if (!mounted || _cancelled) return;
      final cache = await getTemporaryDirectory();
      final directory = _directory = await cache.createTemp('yunhugram-voice-');
      if (!mounted || _cancelled) return;
      await recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          numChannels: 1,
          sampleRate: 44100,
          bitRate: 64000,
        ),
        path: '${directory.path}${Platform.pathSeparator}voice.m4a',
      );
      if (!mounted || _cancelled) {
        await recorder.cancel();
        return;
      }
      setState(
        () => _clock
          ..reset()
          ..start(),
      );
      _limit = Timer(const Duration(hours: 1), () => _finish(send: true));
    } on Exception {
      _notice('voiceRecordFailed');
    } finally {
      if (!_active) await _clear();
      _task = null;
    }
  }

  void _begin({required bool holding}) {
    if (_task != null || _active) return;
    _holding = holding;
    _cancelled = false;
    _task = _start();
  }

  void _finish({required bool send}) {
    _holding = false;
    if (!_active) {
      if (_task != null) _cancelled = true;
      return;
    }
    if (_task != null) return;
    _limit?.cancel();
    setState(() => _clock.stop());
    _task = _stop(send);
  }

  Future<void> _stop(bool send) async {
    final recorder = _recorder!;
    try {
      final millis = _clock.elapsedMilliseconds;
      if (!send || millis < 400) {
        await recorder.cancel();
        return;
      }
      final path = await recorder.stop();
      if (path == null) {
        _notice('voiceRecordFailed');
      } else if (mounted) {
        await widget.onSend(path, ((millis + 500) ~/ 1000).clamp(1, 3600));
      }
    } on Exception {
      _notice('voiceRecordFailed');
    } finally {
      await _clear();
      _task = null;
    }
  }

  Future<void> _clear() async {
    final directory = _directory;
    _directory = null;
    if (directory == null) return;
    try {
      final file = File('${directory.path}${Platform.pathSeparator}voice.m4a');
      if (await file.exists()) await file.delete();
      await directory.delete();
    } on FileSystemException {
      // 系统会清理缓存目录中未能移除的文件。
    }
  }

  void _notice(String key) {
    if (mounted) {
      unawaited(noticeTg(context, widget.strings, widget.strings(key)));
    }
  }

  void _toggle() => _active ? _finish(send: true) : _begin(holding: false);

  Future<void> _disposeRecorder() async {
    await _task;
    final recorder = _recorder;
    if (recorder == null) return;
    try {
      if (_active) await recorder.cancel();
    } on Exception {
      // 录音设备可能已经断开。
    } finally {
      _clock.stop();
      await _clear();
      try {
        await recorder.dispose();
      } on Exception {
        // 页面已离开，不再显示提示。
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _limit?.cancel();
    unawaited(_disposeRecorder());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final sign = Directionality.of(context) == TextDirection.ltr ? -1 : 1;
    return Semantics(
      label: widget.strings(_active ? 'voiceSend' : 'voiceRecord'),
      button: true,
      onTap: _toggle,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _toggle();
              return null;
            },
          ),
        },
        child: GestureDetector(
          excludeFromSemantics: true,
          behavior: HitTestBehavior.opaque,
          onTap: _toggle,
          onLongPressStart: (_) => _begin(holding: true),
          onLongPressMoveUpdate: (event) {
            if (_holding && event.offsetFromOrigin.dx * sign > 76) {
              _finish(send: false);
            }
          },
          onLongPressEnd: (_) {
            if (_holding) _finish(send: true);
          },
          onLongPressCancel: () {
            if (_holding) _finish(send: false);
          },
          child: SizedBox.square(
            dimension: 44,
            child: Center(
              child: TgIcon(
                _active ? 'input_mic_pressed' : 'input_mic',
                color: _active ? p.errorText : p.chat.composer.hint,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
