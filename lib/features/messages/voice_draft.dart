import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// 只播放已经封装完成的文件；续录和删除前释放播放器。
class ChatVoiceDraft extends ChangeNotifier {
  ChatVoiceDraft(this.path, this.duration, this.levels, this.onError);

  final String path;
  final Duration duration;
  final List<double> levels;
  final VoidCallback onError;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  AudioPlayer? _player;
  Future<void>? _pending;
  var _closed = false;
  Duration _position = Duration.zero;
  Duration? _mediaDuration;
  bool playing = false;

  double get progress {
    final total = (_mediaDuration ?? duration).inMicroseconds;
    return total <= 0 ? 0 : (_position.inMicroseconds / total).clamp(0, 1);
  }

  Future<AudioPlayer> _open() async {
    if (_player case final player?) return player;
    final player = AudioPlayer();
    try {
      await player.setReleaseMode(ReleaseMode.stop);
      await player.setSourceDeviceFile(path, mimeType: 'audio/mp4');
      _mediaDuration = await player.getDuration();
    } on Exception {
      await player.dispose();
      rethrow;
    }
    _subscriptions.addAll([
      player.onPositionChanged.listen((position) {
        _position = position;
        if (!_closed) notifyListeners();
      }),
      player.onPlayerComplete.listen((_) {
        _position = Duration.zero;
        playing = false;
        if (!_closed) notifyListeners();
      }),
    ]);
    return _player = player;
  }

  Future<void> _change(Future<void> Function(AudioPlayer) action) async {
    try {
      await action(await _open());
      if (!_closed) notifyListeners();
    } on Exception {
      if (!_closed) onError();
    } finally {
      _pending = null;
    }
  }

  void toggle() {
    if (_closed) return;
    _pending ??= _change((player) async {
      if (playing) {
        await player.pause();
      } else {
        await player.resume();
      }
      playing = !playing;
    });
  }

  void seek(double fraction) {
    if (_closed) return;
    _pending ??= _change((player) async {
      final position = Duration(
        microseconds: ((_mediaDuration ?? duration).inMicroseconds * fraction)
            .round(),
      );
      await player.seek(position);
      _position = position;
    });
  }

  Future<void> close() async {
    _closed = true;
    await _pending;
    try {
      for (final subscription in _subscriptions) {
        await subscription.cancel();
      }
      await _player?.dispose();
    } on Exception {
      // 音频设备断开时仍清理录音文件。
    } finally {
      dispose();
    }
  }
}
