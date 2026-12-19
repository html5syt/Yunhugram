import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as lk;

import 'live_models.dart';

const _screenShareChannel = MethodChannel('yunhugram/screen_share');

/// 封装 LiveKit / WebRTC 的真实音频设备枚举、噪声抑制切换与屏幕共享推流逻辑。
class LiveMediaBridge {
  static bool get isDesktop =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  /// 读取本机可用的扬声器列表。
  static Future<List<LiveAudioDevice>> listAudioOutputs() async {
    try {
      final list = await lk.Hardware.instance.audioOutputs();
      return [
        for (final d in list)
          LiveAudioDevice(
            id: d.deviceId,
            label: d.label.trim().isNotEmpty ? d.label.trim() : d.deviceId,
            kind: d.kind,
            isDefault: d.deviceId == 'default',
          ),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// 读取本机可用的麦克风列表。
  static Future<List<LiveAudioDevice>> listAudioInputs() async {
    try {
      final list = await lk.Hardware.instance.audioInputs();
      return [
        for (final d in list)
          LiveAudioDevice(
            id: d.deviceId,
            label: d.label.trim().isNotEmpty ? d.label.trim() : d.deviceId,
            kind: d.kind,
            isDefault: d.deviceId == 'default',
          ),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// 切换音频输出设备（传 null 或空 ID 时恢复系统默认设备）。
  static Future<void> selectAudioOutput(
    LiveAudioDevice? device, {
    lk.Room? room,
  }) async {
    final targetId = (device == null || device.id.isEmpty) ? 'default' : device.id;
    final targetLabel = (device == null || device.label.isEmpty)
        ? 'Default'
        : device.label;
    final mediaDev = lk.MediaDevice(targetId, targetLabel, 'audiooutput', null);
    try {
      if (room != null) {
        await room.setAudioOutputDevice(mediaDev);
      }
      await lk.Hardware.instance.selectAudioOutput(mediaDev);
    } catch (_) {}
  }

  /// 移动端切换外放扬声器或听筒模式。
  static Future<void> setSpeakerphone(bool enabled) async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      await lk.AudioManager.instance.setSpeakerOutputPreferred(
        enabled,
        force: enabled,
      );
    } catch (_) {}
  }

  /// 切换音频输入设备（传 null 时恢复默认麦克风）；若当前已开麦则立即重启音频采集轨道生效。
  static Future<void> selectAudioInput(
    LiveAudioDevice? device, {
    lk.Room? room,
    lk.LocalParticipant? local,
    required LiveCallSettings settings,
  }) async {
    final targetId = (device == null || device.id.isEmpty) ? 'default' : device.id;
    final targetLabel = (device == null || device.label.isEmpty)
        ? 'Default'
        : device.label;
    final mediaDev = lk.MediaDevice(targetId, targetLabel, 'audioinput', null);
    try {
      if (room != null) {
        await room.setAudioInputDevice(mediaDev);
      }
      if (Platform.isWindows || Platform.isMacOS) {
        await lk.Hardware.instance.selectAudioInput(mediaDev);
      }
      final track = _localMicTrack(local);
      if (track != null) {
        final opts = buildAudioOptions(
          settings.copyWith(
            microphoneId: device?.id ?? '',
            microphone: device?.label ?? '',
          ),
        );
        if (!track.muted) {
          await track.restartTrack(opts);
        } else {
          track.currentOptions = opts;
        }
      }
    } catch (_) {}
  }

  /// 实时更新 WebRTC 噪音抑制配置：开麦状态下立即重启音频轨道使约束生效。
  static Future<void> applyNoiseSuppression(
    bool enabled, {
    lk.LocalParticipant? local,
    required LiveCallSettings settings,
  }) async {
    final track = _localMicTrack(local);
    if (track == null) return;
    final opts = buildAudioOptions(
      settings.copyWith(noiseSuppression: enabled),
    );
    try {
      if (!track.muted) {
        await track.restartTrack(opts);
      } else {
        track.currentOptions = opts;
      }
    } catch (_) {}
  }

  /// 根据当前通话设置生成标准 LiveKit 音频采集约束（回声消除、自动增益、噪音抑制与指定设备）。
  static lk.AudioCaptureOptions buildAudioOptions(LiveCallSettings settings) =>
      lk.AudioCaptureOptions(
        deviceId: settings.microphoneId.isNotEmpty
            ? settings.microphoneId
            : null,
        noiseSuppression: settings.noiseSuppression,
        echoCancellation: true,
        autoGainControl: true,
        stopAudioCaptureOnMute: true,
      );

  /// 开启屏幕共享并将其包装为 `TrackSource.camera` 轨道（按约定视作摄像头画面发往服务端）。
  static Future<({lk.LocalVideoTrack video, lk.LocalAudioTrack? audio})>
  createScreenAsCameraTrack({
    String? sourceId,
    bool captureSystemAudio = false,
  }) async {
    if (Platform.isAndroid) {
      await _screenShareChannel.invokeMethod<void>('startForeground');
      // ignore: experimental_member_use
      final granted = await lk.Hardware.instance.requestCapturePermission();
      if (!granted) {
        await stopAndroidScreenShareService();
        throw StateError('screen_permission_denied');
      }
    }

    final options = lk.ScreenShareCaptureOptions(
      sourceId: sourceId,
      captureScreenAudio: captureSystemAudio,
      maxFrameRate: 30,
    );
    try {
      // ignore: invalid_use_of_internal_member
      final stream = await lk.LocalTrack.createStream(options);
      final videoTracks = stream.getVideoTracks();
      if (videoTracks.isEmpty) {
        await stream.dispose();
        throw StateError('no_screen_video_track');
      }
      // ignore: invalid_use_of_internal_member
      final video = lk.LocalVideoTrack(
        lk.TrackSource.camera,
        stream,
        videoTracks.first,
        options,
      );
      lk.LocalAudioTrack? audio;
      final audioTracks = stream.getAudioTracks();
      if (captureSystemAudio && audioTracks.isNotEmpty) {
        // ignore: invalid_use_of_internal_member
        audio = lk.LocalAudioTrack(
          lk.TrackSource.screenShareAudio,
          stream,
          audioTracks.first,
          const lk.AudioCaptureOptions(
            noiseSuppression: false,
            echoCancellation: false,
            autoGainControl: false,
          ),
        );
      }
      return (video: video, audio: audio);
    } catch (_) {
      if (Platform.isAndroid) {
        await stopAndroidScreenShareService();
      }
      rethrow;
    }
  }

  /// 停止 Android 屏幕共享前台服务。
  static Future<void> stopAndroidScreenShareService() async {
    if (!Platform.isAndroid) return;
    try {
      await _screenShareChannel.invokeMethod<void>('stopForeground');
    } catch (_) {}
  }

  /// 列举桌面端可共享的显示器与窗口列表（供屏幕选择器展示缩略图）。
  static Future<List<rtc.DesktopCapturerSource>> listDesktopScreenSources() async {
    if (!isDesktop) return const [];
    try {
      return await rtc.desktopCapturer.getSources(
        types: [rtc.SourceType.Screen, rtc.SourceType.Window],
        thumbnailSize: rtc.ThumbnailSize(360, 220),
      );
    } catch (_) {
      return const [];
    }
  }

  static lk.LocalAudioTrack? _localMicTrack(lk.LocalParticipant? local) {
    final pub = local?.getTrackPublicationBySource(lk.TrackSource.microphone);
    final track = pub?.track;
    return track is lk.LocalAudioTrack ? track : null;
  }
}
