import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// 语音播放状态快照，仅语音气泡订阅，避免刷新无关消息。
typedef VoicePlaybackState = ({
  String? id,
  bool playing,
  double progress,
  Duration position,
  Duration duration,
});

const VoicePlaybackState _idleVoice = (
  id: null,
  playing: false,
  progress: 0,
  position: Duration.zero,
  duration: Duration.zero,
);

/// 每个聊天共用一个语音播放器，支持播放、暂停、续播与拖动波形跳转进度。
class ChatVoicePlayback extends ValueNotifier<VoicePlaybackState> {
  ChatVoicePlayback() : super(_idleVoice);

  AudioPlayer? _player;
  StreamSubscription<void>? _completed;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  Future<void>? _pending;
  Uri? _currentUri;
  bool _closed = false;

  /// 当前正在播放或暂停的消息编号。
  String? get activeId => value.id;

  /// 切换指定语音消息的播放或暂停状态。
  Future<void> toggle(String id, Uri uri, {int fallbackSeconds = 0}) {
    if (_closed) return Future.value();
    return _pending ??= _toggle(id, uri, fallbackSeconds: fallbackSeconds);
  }

  /// 将指定语音消息拖动跳转到归一化进度位置（0..1）。
  Future<void> seek(
    String id,
    Uri uri,
    double fraction, {
    int fallbackSeconds = 0,
  }) async {
    if (_closed) return;
    final clamped = fraction.clamp(0.0, 1.0);
    if (value.id != id) {
      await toggle(id, uri, fallbackSeconds: fallbackSeconds);
      if (_closed || value.id != id) return;
    }
    final total = value.duration > Duration.zero
        ? value.duration
        : Duration(seconds: fallbackSeconds);
    if (total <= Duration.zero) return;
    final target = Duration(
      milliseconds: (total.inMilliseconds * clamped).round(),
    );
    value = (
      id: id,
      playing: value.playing,
      progress: clamped,
      position: target,
      duration: total,
    );
    try {
      await _player?.seek(target);
    } on Exception {
      // 部分音频源未就绪时忽略本次跳转错误。
    }
  }

  Future<void> _toggle(
    String id,
    Uri uri, {
    required int fallbackSeconds,
  }) async {
    try {
      final player = _ensurePlayer();
      if (value.id == id && _currentUri == uri) {
        if (value.playing) {
          await player.pause();
          if (!_closed) {
            value = (
              id: id,
              playing: false,
              progress: value.progress,
              position: value.position,
              duration: value.duration,
            );
          }
        } else {
          await player.resume();
          if (!_closed) {
            value = (
              id: id,
              playing: true,
              progress: value.progress,
              position: value.position,
              duration: value.duration,
            );
          }
        }
        return;
      }
      await player.stop();
      if (_closed) return;
      _currentUri = uri;
      final total = Duration(seconds: fallbackSeconds);
      value = (
        id: id,
        playing: true,
        progress: 0,
        position: Duration.zero,
        duration: total,
      );
      await player.play(UrlSource(uri.toString(), mimeType: 'audio/mp4'));
    } catch (_) {
      if (!_closed) {
        _currentUri = null;
        value = _idleVoice;
      }
      rethrow;
    } finally {
      _pending = null;
    }
  }

  AudioPlayer _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;
    final player = _player = AudioPlayer();
    _completed = player.onPlayerComplete.listen((_) {
      if (_closed) return;
      _currentUri = null;
      value = _idleVoice;
    });
    _durationSub = player.onDurationChanged.listen((duration) {
      if (_closed || value.id == null || duration <= Duration.zero) return;
      final progress =
          (value.position.inMilliseconds / duration.inMilliseconds).clamp(
            0.0,
            1.0,
          );
      value = (
        id: value.id,
        playing: value.playing,
        progress: progress,
        position: value.position,
        duration: duration,
      );
    });
    _positionSub = player.onPositionChanged.listen((position) {
      if (_closed || value.id == null) return;
      final total = value.duration;
      final progress = total > Duration.zero
          ? (position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0)
          : 0.0;
      value = (
        id: value.id,
        playing: value.playing,
        progress: progress,
        position: position,
        duration: total,
      );
    });
    return player;
  }

  Future<void> _finish() async {
    try {
      await _pending;
    } on Exception {
      // 播放失败由打开语音的操作提示。
    }
    try {
      await _completed?.cancel();
      await _positionSub?.cancel();
      await _durationSub?.cancel();
      await _player?.dispose();
    } on Exception {
      // 播放设备可能已断开。
    }
  }

  @override
  void dispose() {
    _closed = true;
    unawaited(_finish());
    super.dispose();
  }
}
