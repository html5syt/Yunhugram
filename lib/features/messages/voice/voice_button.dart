import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:record/record.dart';

import '../../../core/credentials.dart';
import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/theme/theme.dart';
import 'voice_draft.dart';
import 'voice_recording.dart';
import 'voice_segments.dart';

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
  final _segments = ChatVoiceSegments();
  final _levels = <double>[];
  int _sealedLevels = 0;
  String? get _sealed => _segments.ready;
  Duration _sealedTime = Duration.zero;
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
  bool _active = false, _closing = false, _interrupted = false;
  ChatVoiceDraft? _draft;
  Duration get _elapsed => _sealedTime + _clock.elapsed;
  int get _minimumMilliseconds => ChatVoiceSegments.isWindows ? 200 : 400;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = createTicker(_tick);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _active) {
      _interrupted = true;
      _finish(send: false);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
  }

  void _tick(Duration _) {
    final time = _elapsed;
    final ms = time.inMilliseconds;
    final recording = widget.recording;
    if ((!_reduced || ChatVoiceSegments.canPreview) &&
        ms >= _nextSample &&
        !_sampling) {
      _nextSample = ms + 66;
      unawaited(_sample());
    }
    if (!_reduced) {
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
      if (!_closing && _clock.isRunning && db.isFinite) {
        _targetLevel = ((math.pow(10, db / 40) - .06) / .94)
            .clamp(0, 1)
            .toDouble();
        if (ChatVoiceSegments.canPreview) _levels.add(_targetLevel);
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
      await _segments.start(recorder);
      if (!mounted || _cancelled) {
        await recorder.cancel();
        return;
      }
      setState(() => _active = true);
      _interrupted = false;
      _sealedTime = Duration.zero;
      _sealedLevels = 0;
      _levels.clear();
      widget.onStart();
      widget.recording.begin(
        handsFree: !_holding,
        onCancel: () => _finish(send: false),
      );
      _portal.show();
      _startSegmentClock();
    } on Exception {
      _notice('voiceRecordFailed');
    } finally {
      if (!_active) await _segments.clear();
      _task = null;
    }
  }

  void _begin({required bool holding}) {
    if (_task != null || _active) return;
    _holding = holding;
    _cancelled = false;
    _task = _start();
  }

  void _startSegmentClock() {
    _clock
      ..reset()
      ..start();
    _targetLevel = widget.recording.level = 0;
    _nextSample = _sealedTime.inMilliseconds;
    _ticker.start();
    _limit = Timer(
      const Duration(hours: 1) - _sealedTime,
      () => _finish(send: true),
    );
  }

  void _stopSegmentClock() {
    _clock.stop();
    _ticker.stop();
    _limit?.cancel();
  }

  Future<String> _sealSegment() async {
    final recorder = _recorder!;
    // 续录后立即停止时，编码器可能还没有输出 AAC 帧。
    if (_sealed case final previous? when _clock.elapsedMilliseconds < 160) {
      await recorder.cancel();
      _levels.length = _sealedLevels;
      _clock.reset();
      return previous;
    }
    final path = await _segments.seal(recorder);
    _sealedTime = _elapsed;
    _sealedLevels = _levels.length;
    _clock.reset();
    return path;
  }

  void _pauseControl() {
    if (_task != null || !_active || _closing) return;
    if (_draft == null) {
      if (_elapsed.inMilliseconds < _minimumMilliseconds) return;
      _stopSegmentClock();
    }
    _task = _switchDraft();
  }

  ChatVoiceDraft _makeDraft(String path) => ChatVoiceDraft(
    path,
    _sealedTime,
    List<double>.of(_levels, growable: false),
    () => _notice('voicePreviewFailed'),
    minimumTrim: Duration(
      milliseconds: ChatVoiceSegments.isWindows ? 200 : 1000,
    ),
  );

  Future<String> _trimDraft(ChatVoiceDraft draft) async {
    if (!draft.trimmed) return draft.path;
    final path = await _segments.trim(draft.left, draft.right);
    final start = (draft.left * _levels.length).floor();
    final end = (draft.right * _levels.length).ceil();
    _levels.removeRange(end, _levels.length);
    _levels.removeRange(0, start);
    _sealedLevels = _levels.length;
    _sealedTime = draft.selection;
    return path;
  }

  bool _trimOnResume(ChatVoiceDraft draft) => ChatVoiceSegments.isWindows
      ? draft.trimmed
      : draft.left > .01 || draft.right < .99;

  Future<bool> _confirmTrim(ChatVoiceDraft draft) async {
    if (ChatVoiceSegments.isWindows || !_trimOnResume(draft)) return true;
    final preferences = Credentials();
    try {
      if (await preferences.readVoiceTrimConfirmed()) return true;
    } on Exception {
      // 无法读取偏好时仍提示，不直接裁剪。
    }
    if (!mounted || _closing || _interrupted) return false;
    draft.pause();
    final confirmed = await confirmTg(
      context,
      widget.strings,
      widget.strings('voiceTrimTitle'),
      widget.strings('voiceTrimResumeMessage'),
    );
    if (confirmed) {
      try {
        await preferences.saveVoiceTrimConfirmed();
      } on Exception {
        // 保存偏好失败不影响本次确认。
      }
    }
    return confirmed;
  }

  Future<void> _switchDraft() async {
    var failed = false;
    try {
      if (_draft case final draft?) {
        if (!await _confirmTrim(draft) || _closing || _interrupted) return;
        _draft = null;
        widget.recording.draft.value = null;
        await draft.close();
        if (_closing || _interrupted) return;
        try {
          if (_trimOnResume(draft)) await _trimDraft(draft);
          await _segments.start(_recorder!);
        } on Exception {
          if (!_closing && !_interrupted) {
            final restored = _makeDraft(_sealed!);
            if (_sealed == draft.path) restored.restoreSelection(draft);
            widget.recording.draft.value = restored;
            setState(() => _draft = restored);
            _notice('voiceRecordFailed');
          }
          return;
        }
        if (_closing || _interrupted) {
          await _recorder!.cancel();
          return;
        }
        setState(_startSegmentClock);
      } else {
        final path = await _sealSegment();
        if (_closing || _interrupted) return;
        final draft = _makeDraft(path);
        widget.recording.draft.value = draft;
        setState(() => _draft = draft);
      }
    } on Exception {
      failed = true;
      _notice('voiceRecordFailed');
    } finally {
      _task = null;
      if (!_closing && (_interrupted || failed)) _finish(send: false);
    }
  }

  void _finish({required bool send}) {
    _holding = false;
    if (!_active) {
      if (_task != null) _cancelled = true;
      return;
    }
    if (_task != null || _closing) return;
    final live = _clock.isRunning;
    _stopSegmentClock();
    _portal.hide();
    widget.recording.end();
    widget.recording.draft.value = null;
    setState(() => _active = false);
    _task = _stop(send, live: live);
  }

  Future<void> _stop(bool send, {required bool live}) async {
    try {
      final draft = _draft;
      _draft = null;
      await draft?.close();
      if (!send || _elapsed.inMilliseconds < _minimumMilliseconds) {
        if (live || await _recorder!.isRecording()) await _recorder!.cancel();
        return;
      }
      final path = live ? await _sealSegment() : await _trimDraft(draft!);
      if (!_closing) {
        await widget.onSend(
          path,
          ((_elapsed.inMilliseconds + 500) ~/ 1000).clamp(1, 3600),
        );
      }
    } on Exception {
      _notice('voiceRecordFailed');
    } finally {
      await _segments.clear();
      _task = null;
    }
  }

  void _notice(String key) {
    if (mounted && !_closing) {
      unawaited(noticeTg(context, widget.strings, widget.strings(key)));
    }
  }

  void _toggle() => _active ? _finish(send: true) : _begin(holding: false);

  Future<void> _disposeRecorder() async {
    await _task;
    final recorder = _recorder;
    if (recorder == null) return;
    try {
      await _draft?.close();
      if (await recorder.isRecording()) await recorder.cancel();
    } on Exception {
      // 录音设备可能已经断开。
    } finally {
      _clock.stop();
      await _segments.clear();
      try {
        await recorder.dispose();
      } on Exception {
        // 页面已离开，不再显示提示。
      }
    }
  }

  @override
  void dispose() {
    _closing = true;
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

  Widget _overlay(TgPalette p) => Stack(
    children: [
      if (_draft == null) _circle(p),
      if (widget.recording.locked && ChatVoiceSegments.canPreview)
        Positioned(
          width: 44,
          height: 44,
          left: 0,
          top: 0,
          child: CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            targetAnchor: Alignment.center,
            followerAnchor: Alignment.center,
            offset: const Offset(0, -96),
            child: TgButton(
              label: widget.strings(
                _draft != null
                    ? 'voiceResume'
                    : ChatVoiceSegments.isWindows
                    ? 'voiceStopRecording'
                    : 'voicePause',
              ),
              padding: EdgeInsets.zero,
              onPressed: _pauseControl,
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: p.surface,
                    shape: BoxShape.circle,
                  ),
                  child: SizedBox.square(
                    dimension: 36,
                    child: Center(
                      child: _draft == null
                          ? CustomPaint(
                              size: const Size.square(16),
                              painter: _ListenGlyph(
                                p.chat.composer.send,
                                stop: ChatVoiceSegments.isWindows,
                              ),
                            )
                          : TgIcon(
                              'input_mic',
                              size: 20,
                              color: p.chat.composer.send,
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

  Widget _circle(TgPalette p) => Positioned(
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
                    child: _draft == null
                        ? TgIcon('input_mic', color: p.chat.composer.hint)
                        : TgIcon('msg_send', color: p.chat.composer.send),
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
