import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:fvp/mdk.dart' as mdk;

/// 只播放已经封装完成的文件；续录和删除前释放播放器。
class ChatVoiceDraft extends ChangeNotifier {
  ChatVoiceDraft(
    this.path,
    this.duration,
    this.levels,
    this.onError, {
    this.minimumTrim = const Duration(seconds: 1),
  });

  final String path;
  final Duration duration, minimumTrim;
  final List<double> levels;
  final VoidCallback onError;
  StreamSubscription<({mdk.MediaStatus oldValue, mdk.MediaStatus newValue})>?
  _statusSub;
  StreamSubscription<
    ({mdk.PlaybackState oldValue, mdk.PlaybackState newValue})
  >?
  _stateSub;
  Timer? _ticker;
  mdk.Player? _player;
  Future<void>? _pending;
  var _closed = false;
  var _left = 0.0, _right = 1.0;
  double? _position, _hold;
  Duration? _mediaDuration;
  bool playing = false;

  double get left => _left;
  double get right => _right;
  bool get trimmed => left > 0 || right < 1;
  bool get scrubbing => _hold != null;
  bool get played => _position != null || scrubbing;
  double get progress => (_hold ?? _position ?? right).clamp(left, right);
  Duration get selection => (_mediaDuration ?? duration) * (right - left);

  void trim({
    required bool start,
    required double fraction,
    required double gap,
  }) {
    final total = (_mediaDuration ?? duration).inMicroseconds;
    final minimum = (total > 0 ? minimumTrim.inMicroseconds / total : 1.0)
        .clamp(gap, 1.0);
    if (start) {
      _left = fraction.clamp(0.0, (right - minimum).clamp(0.0, 1.0));
    } else {
      _right = fraction.clamp((left + minimum).clamp(0.0, 1.0), 1.0);
    }
    notifyListeners();
  }

  void restoreSelection(ChatVoiceDraft previous) {
    _left = previous.left;
    _right = previous.right;
    _mediaDuration = previous._mediaDuration;
  }

  void hold(double? fraction) {
    _hold = fraction;
    notifyListeners();
  }

  Future<mdk.Player> _open() async {
    if (_player case final player?) return player;
    final player = mdk.Player();
    player.activeVideoTracks = const [];
    player.activeSubtitleTracks = const [];
    player.loop = 0;
    try {
      player.media = path;
      await player.prepare();
      final durMs = player.mediaInfo.duration;
      if (durMs > 0) {
        _mediaDuration = Duration(milliseconds: durMs);
      }
    } on Exception {
      player.dispose();
      rethrow;
    }
    _statusSub = player.onMediaStatus.listen((event) {
      if (_closed) return;
      if (event.newValue.test(mdk.MediaStatus.loaded)) {
        final durMs = player.mediaInfo.duration;
        if (durMs > 0) {
          _mediaDuration = Duration(milliseconds: durMs);
          notifyListeners();
        }
      }
    });
    _stateSub = player.onStateChanged.listen((event) {
      if (_closed) return;
      if (event.oldValue == mdk.PlaybackState.playing &&
          event.newValue == mdk.PlaybackState.stopped &&
          playing) {
        _ticker?.cancel();
        _ticker = null;
        _position = right;
        playing = false;
        notifyListeners();
      }
    });
    return _player = player;
  }

  void _startTicker(mdk.Player player) {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (_closed || !playing) return;
      final totalMs = (_mediaDuration ?? duration).inMilliseconds;
      if (totalMs <= 0) return;
      _position = (player.position / totalMs).clamp(0.0, 1.0);
      if (right < 1 && _position! >= right) {
        playing = false;
        _ticker?.cancel();
        _ticker = null;
        _change(() async {
          player.state = mdk.PlaybackState.paused;
          await _seek(player, right);
        });
      }
      notifyListeners();
    });
  }

  Future<void> _seek(mdk.Player player, double fraction) async {
    final targetMs = ((_mediaDuration ?? duration).inMilliseconds * fraction)
        .round();
    await player.seek(
      position: targetMs,
      flags: const mdk.SeekFlag(mdk.SeekFlag.fromStart),
    );
    _position = fraction;
  }

  void _change(Future<void> Function() action) {
    if (_closed) return;
    _pending = (_pending ?? Future<void>.value()).then((_) async {
      if (_closed) return;
      try {
        await action();
        if (!_closed) notifyListeners();
      } on Exception {
        playing = false;
        _ticker?.cancel();
        _ticker = null;
        if (!_closed) {
          notifyListeners();
          onError();
        }
      }
    });
  }

  void pause() => _change(() async {
    playing = false;
    _ticker?.cancel();
    _ticker = null;
    _player?.state = mdk.PlaybackState.paused;
  });

  void playFrom(double fraction) => _change(() async {
    final player = await _open();
    final start = (fraction >= right ? left : fraction).clamp(left, right);
    await _seek(player, start);
    player.state = mdk.PlaybackState.playing;
    playing = true;
    _startTicker(player);
  });

  void toggle() => _change(() async {
    final player = await _open();
    if (playing) {
      playing = false;
      _ticker?.cancel();
      _ticker = null;
      player.state = mdk.PlaybackState.paused;
    } else {
      final position = _position ?? right;
      if (position < left || position >= right) await _seek(player, left);
      player.state = mdk.PlaybackState.playing;
      playing = true;
      _startTicker(player);
    }
  });

  Future<void> close() async {
    _closed = true;
    _ticker?.cancel();
    _ticker = null;
    await _pending;
    try {
      await _statusSub?.cancel();
      _statusSub = null;
      await _stateSub?.cancel();
      _stateSub = null;
      _player?.dispose();
      _player = null;
    } on Exception {
      // 音频设备断开时仍清理录音文件。
    } finally {
      dispose();
    }
  }
}
