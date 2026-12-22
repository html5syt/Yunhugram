import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:fvp/mdk.dart' as mdk;

/// Telegram 官方界面与通话音效管理器（使用 `assets/telegram/sounds/` 内的原版音频素材）。
/// 统一经由内置轻量级 MDK 引擎直接播放纯音频流，不创建视频纹理；测试环境下自动静默跳过。
class TgUiSounds {
  TgUiSounds._();

  static final TgUiSounds instance = TgUiSounds._();

  mdk.Player? _effectPlayer;
  mdk.Player? _loopPlayer;
  String? _activeLoopAsset;

  static bool get _isTestBinding =>
      WidgetsBinding.instance.runtimeType.toString().contains('Test');

  /// 播放单次界面或通话提示音。
  Future<void> play(
    String assetRelativePath, {
    bool enabled = true,
    double volume = 0.85,
  }) async {
    if (!enabled || _isTestBinding) return;
    try {
      final player = _effectPlayer ??= _createAudioPlayer();
      player.state = mdk.PlaybackState.stopped;
      player.loop = 0;
      player.volume = volume.clamp(0.0, 1.0);
      player.setAsset('assets/$assetRelativePath');
      player.state = mdk.PlaybackState.playing;
    } catch (_) {}
  }

  /// 循环播放正在连接或振铃提示音，直至调用 [stopLoop]。
  Future<void> startLoop(
    String assetRelativePath, {
    bool enabled = true,
    double volume = 0.72,
  }) async {
    if (!enabled || _isTestBinding) return;
    if (_activeLoopAsset == assetRelativePath) return;
    _activeLoopAsset = assetRelativePath;
    try {
      final player = _loopPlayer ??= _createAudioPlayer();
      player.state = mdk.PlaybackState.stopped;
      player.loop = -1;
      player.volume = volume.clamp(0.0, 1.0);
      player.setAsset('assets/$assetRelativePath');
      player.state = mdk.PlaybackState.playing;
    } catch (_) {
      _activeLoopAsset = null;
    }
  }

  /// 停止当前循环播放的提示音。
  Future<void> stopLoop() async {
    _activeLoopAsset = null;
    if (_isTestBinding) return;
    try {
      _loopPlayer?.state = mdk.PlaybackState.stopped;
    } catch (_) {}
  }

  mdk.Player _createAudioPlayer() {
    final player = mdk.Player();
    player.activeVideoTracks = const [];
    player.activeSubtitleTracks = const [];
    return player;
  }

  // ── 语义化便捷方法 ─────────────────────────────────────────────

  Future<void> playMessageSent({bool enabled = true}) =>
      play('telegram/sounds/sound_out.wav', enabled: enabled, volume: 0.65);

  Future<void> playMessageReceived({bool enabled = true}) =>
      play('telegram/sounds/sound_in.wav', enabled: enabled, volume: 0.7);

  Future<void> playMessageNotification({bool enabled = true}) =>
      play('telegram/sounds/msg_incoming.mp3', enabled: enabled, volume: 0.85);

  Future<void> startIncomingRing({bool enabled = true}) =>
      startLoop('telegram/sounds/call_incoming.mp3', enabled: enabled, volume: 0.9);

  Future<void> startCallConnecting({bool enabled = true}) => startLoop(
    'telegram/sounds/voicechat_connecting.mp3',
    enabled: enabled,
    volume: 0.7,
  );

  Future<void> stopCallConnecting() => stopLoop();

  Future<void> playCallJoined({bool enabled = true}) async {
    await stopLoop();
    await play(
      'telegram/sounds/voicechat_join.mp3',
      enabled: enabled,
      volume: 0.85,
    );
  }

  Future<void> playCallLeft({bool enabled = true}) async {
    await stopLoop();
    await play(
      'telegram/sounds/voicechat_leave.mp3',
      enabled: enabled,
      volume: 0.85,
    );
  }

  Future<void> playCallFailed({bool enabled = true}) async {
    await stopLoop();
    await play(
      'telegram/sounds/voip_failed.mp3',
      enabled: enabled,
      volume: 0.85,
    );
  }

  Future<void> playCallBusy({bool enabled = true}) async {
    await stopLoop();
    await play('telegram/sounds/voip_busy.mp3', enabled: enabled, volume: 0.85);
  }

  Future<void> playCallEnd({bool enabled = true}) async {
    await stopLoop();
    await play('telegram/sounds/voip_end.mp3', enabled: enabled, volume: 0.85);
  }

  Future<void> playRecordStart({bool enabled = true}) =>
      play('telegram/sounds/voip_recordstart.mp3', enabled: enabled, volume: 0.85);

  Future<void> playAllowTalk({bool enabled = true}) =>
      play('telegram/sounds/voip_onallowtalk.mp3', enabled: enabled, volume: 0.8);
}
