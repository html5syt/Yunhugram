import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../media/transfer.dart';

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

/// 每个聊天共用一个语音播放器：先经带云湖来源请求头的传输器缓存到本地再播放，兼容 Windows 与 Android。
class ChatVoicePlayback extends ValueNotifier<VoicePlaybackState> {
  ChatVoicePlayback() : super(_idleVoice);

  AudioPlayer? _player;
  StreamSubscription<void>? _completed;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  Future<void>? _pending;
  Uri? _currentUri;
  final _cache = <Uri, String>{};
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

  String _extFromUri(Uri uri) {
    final seg = uri.pathSegments.lastOrNull ?? '';
    final dot = seg.lastIndexOf('.');
    if (dot > 0 && seg.length - dot <= 6) {
      final ext = seg.substring(dot).toLowerCase();
      if (const {'.m4a', '.mp4', '.mp3', '.wav', '.ogg', '.aac', '.amr'}
          .contains(ext)) {
        return ext;
      }
    }
    return '.m4a';
  }

  Future<Source> _resolveSource(Uri uri) async {
    if (uri.scheme == 'file') {
      return DeviceFileSource(uri.toFilePath());
    }
    final cached = _cache[uri];
    if (cached != null && await File(cached).exists()) {
      return DeviceFileSource(cached);
    }
    final tempRoot = await getTemporaryDirectory();
    final dir = Directory(
      '${tempRoot.path}${Platform.pathSeparator}yunhugram_cache',
    );
    if (!await dir.exists()) await dir.create(recursive: true);
    final ext = _extFromUri(uri);
    final hash = uri.toString().hashCode.toUnsigned(32).toRadixString(16);
    final file = File('${dir.path}${Platform.pathSeparator}voice_$hash$ext');
    if (!await file.exists() || await file.length() == 0) {
      final transfer = ChatMediaTransfer();
      try {
        await transfer.save(uri, file, (_) {});
      } finally {
        transfer.close();
      }
    }
    _cache[uri] = file.path;
    return DeviceFileSource(file.path);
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
      final source = await _resolveSource(uri);
      if (_closed) return;
      await player.setReleaseMode(ReleaseMode.stop);
      await player.play(source);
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
          : value.progress;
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

  @override
  void dispose() {
    _closed = true;
    unawaited(_completed?.cancel());
    unawaited(_positionSub?.cancel());
    unawaited(_durationSub?.cancel());
    final player = _player;
    _player = null;
    if (player != null) unawaited(player.dispose());
    super.dispose();
  }
}
