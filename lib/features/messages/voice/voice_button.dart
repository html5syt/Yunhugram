import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:record/record.dart';

import '../../../core/credentials.dart';
import '../../../core/notifications.dart';
import '../../../l10n/strings.dart';
import '../../../ui/platform.dart';
import '../../../ui/theme/preferences.dart';
import '../../../ui/theme/theme.dart';
import 'desktop_audio.dart';
import 'voice_draft.dart';
import 'voice_recording.dart';
import 'voice_overlay.dart';
import 'voice_segments.dart';
import '../../../ui/toast.dart';
import '../../../ui/dialogs.dart';

part 'voice_session.dart';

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
  bool _pendingLock = false;
  int? _pointerId;
  Offset? _pointerDownPos;
  ChatVoiceDraft? _draft;
  Duration get _elapsed => _sealedTime + _clock.elapsed;
  int get _minimumMilliseconds => ChatVoiceSegments.isWindows ? 200 : 400;

  void _update(VoidCallback fn) => setState(fn);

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
      if (_segments.usingNativeWindows) {
        final level = await DesktopAudioCapture.getLevel();
        if (!_closing && _clock.isRunning) {
          _targetLevel = level;
          if (ChatVoiceSegments.canPreview) _levels.add(_targetLevel);
        }
      } else {
        final db = (await _recorder!.getAmplitude()).current;
        if (!_closing && _clock.isRunning && db.isFinite) {
          _targetLevel = ((math.pow(10, db / 40) - .06) / .94)
              .clamp(0, 1)
              .toDouble();
          if (ChatVoiceSegments.canPreview) _levels.add(_targetLevel);
        }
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
      if (!ChatVoiceSegments.isWindows) {
        final alreadyGranted = await NotificationService.instance
            .hasRuntimePermission('microphone');
        if (!alreadyGranted) {
          final granted = await NotificationService.instance
              .requestRuntimePermission('microphone');
          if (!granted) {
            _notice('voicePermission');
            return;
          }
          // 首次授权系统弹窗会打断按住手势，授权完成后提示用户长按录制。
          if (!mounted || _cancelled || !_holding) {
            if (mounted && !_closing) {
              showTgToast(context, widget.strings('voiceHoldHint'));
            }
            return;
          }
        }
        if (!await recorder.hasPermission(request: false)) {
          final granted = await recorder.hasPermission(request: true);
          if (!granted) {
            _notice('voicePermission');
            return;
          }
          if (!mounted || _cancelled || !_holding) return;
        }
        // 防短按误触：等待 120ms 确认用户正在按住，避免 0ms 启停 MediaCodec/MediaMuxer 在 Android 14 上崩溃。
        if (_holding) {
          await Future<void>.delayed(const Duration(milliseconds: 120));
          if (!mounted || _cancelled || !_holding) {
            if (mounted && !_closing) {
              showTgToast(context, widget.strings('voiceHoldHint'));
            }
            return;
          }
        }
      }
      if (!mounted || _cancelled) return;
      final micId = TgPreferences.readOf(context).preferredMicId;
      await _segments.start(recorder, deviceId: micId);
      if (!mounted || _cancelled) {
        await _segments.cancelActive(recorder);
        return;
      }
      setState(() => _active = true);
      _interrupted = false;
      _sealedTime = Duration.zero;
      _sealedLevels = 0;
      _levels.clear();
      widget.onStart();
      final lockedNow = !_holding || _pendingLock;
      _pendingLock = false;
      if (lockedNow) _holding = false;
      widget.recording.begin(
        handsFree: lockedNow,
        onCancel: () => _finish(send: false),
      );
      _portal.show();
      _startSegmentClock();
    } catch (_) {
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
    _pendingLock = false;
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
        if (live || _segments.usingNativeWindows || await _recorder!.isRecording()) {
          await _segments.cancelActive(_recorder!);
        }
        return;
      }
      final path = live ? await _sealSegment() : await _trimDraft(draft!);
      if (!_closing) {
        await widget.onSend(
          path,
          ((_elapsed.inMilliseconds + 500) ~/ 1000).clamp(1, 3600),
        );
      }
    } catch (_) {
      _notice('voiceRecordFailed');
    } finally {
      await _segments.clear();
      _task = null;
    }
  }

  void _notice(String key) {
    if (mounted && !_closing) {
      showTgToast(context, widget.strings(key), error: true);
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
    if (slide >= 1) {
      _pointerId = null;
      _pointerDownPos = null;
      _finish(send: false);
    } else if (lift >= 1 && slide < .35) {
      _holding = false;
      _pointerId = null;
      _pointerDownPos = null;
      if (_active) {
        setState(() => widget.recording.locked = true);
        widget.recording.slide = widget.recording.lift = 0;
      } else {
        _pendingLock = true;
      }
    } else if (_active) {
      widget.recording.slide = slide;
      widget.recording.lift = lift;
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    if (event.buttons != 0 && (event.buttons & 1) == 0) return;
    if (_active) {
      if (widget.recording.locked || _draft != null) {
        _finish(send: true);
      }
      return;
    }
    _pointerId = event.pointer;
    _pointerDownPos = event.position;
    _begin(holding: true);
  }

  void _onPointerMove(PointerMoveEvent event, int sign) {
    if (_pointerId != event.pointer || _pointerDownPos == null) return;
    _drag(event.position - _pointerDownPos!, sign);
  }

  void _onPointerUp(PointerUpEvent event) {
    if (_pointerId != event.pointer) return;
    _pointerId = null;
    _pointerDownPos = null;
    if (!_holding) return;
    if (!_active) {
      _holding = false;
      _cancelled = true;
      return;
    }
    _finish(send: _elapsed.inMilliseconds >= _minimumMilliseconds);
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (_pointerId != event.pointer) return;
    _pointerId = null;
    _pointerDownPos = null;
    if (_holding) _finish(send: false);
  }

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final sign = Directionality.of(context) == TextDirection.ltr ? -1 : 1;
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (_) => VoiceRecordOverlay(
        link: _link,
        palette: p,
        strings: widget.strings,
        recording: widget.recording,
        hasDraft: _draft != null,
        reducedMotion: _reduced,
        onPauseControl: _pauseControl,
      ),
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
              behavior: HitTestBehavior.opaque,
              onPointerDown: _onPointerDown,
              onPointerMove: (event) => _onPointerMove(event, sign),
              onPointerUp: _onPointerUp,
              onPointerCancel: _onPointerCancel,
              child: SizedBox(
                  width: tgIsDesktopLayout(context) ? 40 : 44,
                  height: tgIsDesktopLayout(context) ? 46 : 44,
                  child: Center(
                    child: _draft == null
                        ? TgIcon(
                            'input_mic',
                            size: tgIsDesktopLayout(context) ? 22 : 24,
                            color: tgIsDesktopLayout(context)
                                ? p.desktopComposer.hint
                                : p.chat.composer.hint,
                          )
                        : TgIcon(
                            'msg_send',
                            size: tgIsDesktopLayout(context) ? 22 : 24,
                            color: tgIsDesktopLayout(context)
                                ? p.desktopComposer.send
                                : p.chat.composer.send,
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

