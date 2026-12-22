import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:fvp/mdk.dart' as mdk;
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

/// 每个聊天共用一个语音播放器：先经带云湖来源请求头的传输器缓存到本地再播放，兼容桌面与移动端。
class ChatVoicePlayback extends ValueNotifier<VoicePlaybackState> {
  ChatVoicePlayback() : super(_idleVoice);

  mdk.Player? _player;
  StreamSubscription<({mdk.MediaStatus oldValue, mdk.MediaStatus newValue})>?
  _statusSub;
  Timer? _ticker;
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
    final targetMs = (total.inMilliseconds * clamped).round();
    value = (
      id: id,
      playing: value.playing,
      progress: clamped,
      position: Duration(milliseconds: targetMs),
      duration: total,
    );
    try {
      await _player?.seek(position: targetMs);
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

  Future<String> _resolvePath(Uri uri) async {
    if (uri.scheme == 'file') {
      return File.fromUri(uri).path;
    }
    final existing = _cache[uri];
    if (existing != null && await File(existing).exists()) {
      return existing;
    }
    final tempRoot = await getTemporaryDirectory();
    final dir = Directory(
      '${tempRoot.path}${Platform.pathSeparator}yunhugram_voice',
    );
    if (!await dir.exists()) await dir.create(recursive: true);
    final hash = uri.toString().hashCode.toUnsigned(32).toRadixString(16);
    final file = File(
      '${dir.path}${Platform.pathSeparator}v_$hash${_extFromUri(uri)}',
    );
    if (!await file.exists() || await file.length() == 0) {
      final transfer = ChatMediaTransfer();
      try {
        await transfer.save(uri, file, (_) {});
      } finally {
        transfer.close();
      }
    }
    _cache[uri] = file.path;
    return file.path;
  }

  mdk.Player _ensurePlayer() {
    if (_player case final existing?) return existing;
    final player = mdk.Player();
    player.activeVideoTracks = const [];
    player.activeSubtitleTracks = const [];
    player.loop = 0;
    _statusSub = player.onMediaStatus.listen((event) {
      if (_closed) return;
      if (event.newValue.test(mdk.MediaStatus.end)) {
        _ticker?.cancel();
        _ticker = null;
        value = _idleVoice;
      } else if (event.newValue.test(mdk.MediaStatus.loaded)) {
        final durMs = player.mediaInfo.duration;
        if (durMs > 0 && value.id != null) {
          final dur = Duration(milliseconds: durMs);
          final pos = value.position > dur ? dur : value.position;
          value = (
            id: value.id,
            playing: value.playing,
            progress: durMs > 0 ? (pos.inMilliseconds / durMs).clamp(0.0, 1.0) : 0,
            position: pos,
            duration: dur,
          );
        }
      }
    });
    return _player = player;
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 80), (_) {
      if (_closed || !value.playing || value.id == null) return;
      final player = _player;
      if (player == null) return;
      final durMs = player.mediaInfo.duration > 0
          ? player.mediaInfo.duration
          : value.duration.inMilliseconds;
      final posMs = player.position.clamp(0, durMs > 0 ? durMs : 1 << 30);
      final duration = durMs > 0 ? Duration(milliseconds: durMs) : value.duration;
      final progress = durMs > 0 ? (posMs / durMs).clamp(0.0, 1.0) : 0.0;
      value = (
        id: value.id,
        playing: true,
        progress: progress,
        position: Duration(milliseconds: posMs),
        duration: duration,
      );
    });
  }

  Future<void> _toggle(
    String id,
    Uri uri, {
    int fallbackSeconds = 0,
  }) async {
    try {
      final player = _ensurePlayer();
      if (value.id == id && _currentUri == uri) {
        if (value.playing) {
          player.state = mdk.PlaybackState.paused;
          _ticker?.cancel();
          _ticker = null;
          value = (
            id: id,
            playing: false,
            progress: value.progress,
            position: value.position,
            duration: value.duration,
          );
        } else {
          player.state = mdk.PlaybackState.playing;
          value = (
            id: id,
            playing: true,
            progress: value.progress,
            position: value.position,
            duration: value.duration,
          );
          _startTicker();
        }
        return;
      }
      _ticker?.cancel();
      _ticker = null;
      player.state = mdk.PlaybackState.stopped;
      final path = await _resolvePath(uri);
      if (_closed) return;
      _currentUri = uri;
      final initialDuration = Duration(seconds: fallbackSeconds);
      value = (
        id: id,
        playing: true,
        progress: 0,
        position: Duration.zero,
        duration: initialDuration,
      );
      player.media = path;
      player.state = mdk.PlaybackState.playing;
      _startTicker();
    } on Exception {
      _ticker?.cancel();
      _ticker = null;
      if (!_closed) value = _idleVoice;
    } finally {
      _pending = null;
    }
  }

  /// 停止当前语音播放并重置状态。
  Future<void> stop() async {
    _ticker?.cancel();
    _ticker = null;
    if (_closed) return;
    value = _idleVoice;
    _currentUri = null;
    try {
      _player?.state = mdk.PlaybackState.stopped;
    } catch (_) {}
  }

  @override
  void dispose() {
    _closed = true;
    _ticker?.cancel();
    _ticker = null;
    unawaited(_statusSub?.cancel());
    _statusSub = null;
    final player = _player;
    _player = null;
    if (player != null) player.dispose();
    super.dispose();
  }
}
