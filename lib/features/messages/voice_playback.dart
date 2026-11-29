import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// 每个聊天只启用一个播放器，只有语音气泡关注播放状态。
class ChatVoicePlayback extends ValueNotifier<String?> {
  ChatVoicePlayback() : super(null);

  AudioPlayer? _player;
  StreamSubscription<void>? _completed;
  Future<void>? _pending;
  bool _closed = false;

  Future<void> toggle(String id, Uri uri) {
    if (_closed) return Future.value();
    return _pending ??= _play(id, uri);
  }

  Future<void> _play(String id, Uri uri) async {
    try {
      final player = _player ??= AudioPlayer();
      _completed ??= player.onPlayerComplete.listen((_) {
        if (!_closed) value = null;
      });
      final stopOnly = value == id;
      await player.stop();
      if (_closed) return;
      if (stopOnly) {
        value = null;
      } else {
        value = id;
        await player.play(UrlSource(uri.toString(), mimeType: 'audio/mp4'));
      }
    } catch (_) {
      if (!_closed) value = null;
      rethrow;
    } finally {
      _pending = null;
    }
  }

  Future<void> _finish() async {
    try {
      await _pending;
    } on Exception {
      // 播放失败由打开语音的操作提示。
    }
    try {
      await _completed?.cancel();
      await _player?.dispose();
    } on Exception {
      // 播放设备可能已经断开。
    }
  }

  @override
  void dispose() {
    _closed = true;
    unawaited(_finish());
    super.dispose();
  }
}
