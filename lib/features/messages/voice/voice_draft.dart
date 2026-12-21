import 'dart:async';

import 'package:media_kit/media_kit.dart';
import 'package:flutter/foundation.dart';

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
  final _subscriptions = <StreamSubscription<dynamic>>[];
  Player? _player;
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

  Future<Player> _open() async {
    if (_player case final player?) return player;
    final player = Player();
    try {
      await player.setPlaylistMode(PlaylistMode.none);
      await player.open(Media(path), play: false);
      if (player.state.duration > Duration.zero) {
        _mediaDuration = player.state.duration;
      }
    } on Exception {
      await player.dispose();
      rethrow;
    }
    _subscriptions.addAll([
      player.stream.duration.listen((d) {
        if (_closed || d <= Duration.zero) return;
        _mediaDuration = d;
        notifyListeners();
      }),
      player.stream.position.listen((position) {
        if (_closed) return;
        final total = (_mediaDuration ?? duration).inMicroseconds;
        if (total <= 0) return;
        _position = position.inMicroseconds / total;
        if (playing && right < 1 && _position! >= right) {
          playing = false;
          _change(() async {
            await player.pause();
            await _seek(player, right);
          });
        }
        notifyListeners();
      }),
      player.stream.completed.listen((done) {
        if (_closed || !done) return;
        _position = right;
        playing = false;
        notifyListeners();
      }),
    ]);
    return _player = player;
  }

  Future<void> _seek(Player player, double fraction) async {
    final position = (_mediaDuration ?? duration) * fraction;
    await player.seek(position);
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
        if (!_closed) {
          notifyListeners();
          onError();
        }
      }
    });
  }

  void pause() => _change(() async {
    playing = false;
    await _player?.pause();
  });

  void playFrom(double fraction) => _change(() async {
    final player = await _open();
    final start = (fraction >= right ? left : fraction).clamp(left, right);
    await _seek(player, start);
    await player.play();
    playing = true;
  });

  void toggle() => _change(() async {
    final player = await _open();
    if (playing) {
      playing = false;
      await player.pause();
    } else {
      final position = _position ?? right;
      if (position < left || position >= right) await _seek(player, left);
      await player.play();
      playing = true;
    }
  });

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
