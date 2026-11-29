import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../l10n/strings.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme.dart';
import 'voice_recording.dart';

/// 按住录音，松开发送，向前拖动取消。也可点击开始，再点击发送。
class ChatVoiceButton extends StatefulWidget {
  const ChatVoiceButton({
    required this.strings,
    required this.onSend,
    required this.recording,
    required this.onStart,
    super.key,
  });

  final Strings strings;
  final ChatVoiceRecording recording;
  final VoidCallback onStart;
  final Future<void> Function(String path, int seconds) onSend;

  @override
  State<ChatVoiceButton> createState() => _ChatVoiceButtonState();
}

class _ChatVoiceButtonState extends State<ChatVoiceButton>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  AudioRecorder? _recorder;
  Directory? _directory;
  Future<void>? _task;
  final _clock = Stopwatch();
  final _link = LayerLink();
  final _portal = OverlayPortalController();
  late final Ticker _ticker;
  int _nextSample = 0;
  bool _sampling = false, _reduced = false;
  double _targetLevel = 0;
  static const _cancelDistance = 80.0, _lockDistance = 57.0;
  Timer? _limit;
  bool _holding = false, _cancelled = false;
  bool get _active => _clock.isRunning;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = createTicker(_tick);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _active) _finish(send: false);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
  }

  void _tick(Duration _) {
    final time = _clock.elapsed;
    final ms = time.inMilliseconds;
    final recording = widget.recording;
    if (!_reduced) {
      if (ms >= _nextSample && !_sampling) {
        _nextSample = ms + 66;
        unawaited(_sample());
      }
      recording.level += (_targetLevel - recording.level) * .18;
    }
    if (!_reduced || ms - recording.frames.value.inMilliseconds >= 32) {
      recording.frames.value = time;
    }
  }

  Future<void> _sample() async {
    _sampling = true;
    try {
      final db = (await _recorder!.getAmplitude()).current;
      if (mounted && _active && db.isFinite) {
        _targetLevel = ((math.pow(10, db / 40) - .06) / .94)
            .clamp(0, 1)
            .toDouble();
      }
    } on Exception {
      // 读不到响度时继续录音，不显示声波变化。
      _targetLevel = 0;
    } finally {
      _sampling = false;
    }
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
      _nextSample = 0;
      _targetLevel = 0;
      widget.onStart();
      widget.recording.begin(
        handsFree: !_holding,
        onCancel: () => _finish(send: false),
      );
      _portal.show();
      _ticker.start();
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
    _ticker.stop();
    _portal.hide();
    widget.recording.end();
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
    _ticker.dispose();
    unawaited(_disposeRecorder());
    super.dispose();
  }

  void _drag(Offset delta, int sign) {
    if (!_holding) return;
    final slide = (delta.dx * sign / _cancelDistance).clamp(0.0, 1.0);
    final lift = (-delta.dy / _lockDistance).clamp(0.0, 1.0);
    if (slide == 1) {
      _finish(send: false);
    } else if (lift == 1 && slide < .3) {
      _holding = false;
      if (_active) {
        setState(() => widget.recording.locked = true);
        widget.recording.slide = widget.recording.lift = 0;
      }
    } else if (_active) {
      widget.recording.slide = slide;
      widget.recording.lift = lift;
    }
  }

  Widget _overlay(TgPalette p) => Positioned(
    width: ChatVoiceCirclePainter.diameter,
    height: 310,
    left: 0,
    top: 0,
    child: CompositedTransformFollower(
      link: _link,
      showWhenUnlinked: false,
      targetAnchor: Alignment.center,
      followerAnchor: Alignment.center,
      child: IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: ChatVoiceCirclePainter(
              widget.recording,
              p.chat.composer.send,
              p.surface,
              p.chat.composer.hint,
              _reduced,
            ),
            child: Center(
              child: widget.recording.locked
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

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final sign = Directionality.of(context) == TextDirection.ltr ? -1 : 1;
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (_) => _overlay(p),
      child: CompositedTransformTarget(
        link: _link,
        child: Semantics(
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
            child: Listener(
              onPointerCancel: (_) {
                if (_holding) _finish(send: false);
              },
              child: GestureDetector(
                excludeFromSemantics: true,
                behavior: HitTestBehavior.opaque,
                onTap: _toggle,
                onLongPressStart: (_) => _begin(holding: true),
                onLongPressMoveUpdate: (event) =>
                    _drag(event.offsetFromOrigin, sign),
                onLongPressEnd: (_) {
                  if (_holding) _finish(send: true);
                },
                onLongPressCancel: () {
                  if (_holding) _finish(send: false);
                },
                child: SizedBox.square(
                  dimension: 44,
                  child: Center(
                    child: TgIcon('input_mic', color: p.chat.composer.hint),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
