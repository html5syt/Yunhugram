import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
// ignore: implementation_imports
import 'package:flutter_webrtc/src/native/media_stream_impl.dart'
    as rtc_native;
import 'package:livekit_client/livekit_client.dart' as lk;

import 'live_models.dart';

const _screenShareChannel = MethodChannel('yunhugram/screen_share');
const _liveNativeChannel = MethodChannel('yunhugram/live_native');

typedef CallAudioChunkHandler =
    void Function(Uint8List pcm, int sampleRate, int channels);

/// 封装 LiveKit / WebRTC 的真实音频设备枚举、噪声抑制切换与屏幕共享推流逻辑。
class LiveMediaBridge {
  static CallAudioChunkHandler? _callAudioHandler;
  static VoidCallback? _onAndroidScreenShareStopped;
  static bool _screenShareHandlerBound = false;
  static bool _nativeHandlerBound = false;
  static bool _webrtcHardwareInitialized = false;

  /// 在硬件加速可用时优先启用 WebRTC 硬件编解码与音频处理，提升音视频通话效率。
  static Future<void> ensureHardwareAccelerationInitialized() async {
    if (_webrtcHardwareInitialized) return;
    _webrtcHardwareInitialized = true;
    if (!Platform.isAndroid) return;
    try {
      await rtc.WebRTC.initialize(
        options: const {
          'androidUseHardwareAudioProcessing': true,
          'forceSWCodec': false,
        },
      );
    } catch (_) {}
  }

  /// 在 Android 屏幕共享启动后开启系统伴音内录，并混入上行音频通道。
  static Future<bool> startAndroidScreenSystemAudio({
    bool suppressMic = false,
  }) async {
    if (!Platform.isAndroid) return false;
    try {
      final ok = await _screenShareChannel.invokeMethod<bool>(
        'startSystemAudio',
        {'suppressMic': suppressMic},
      );
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  /// 调整 Android 屏幕伴音混流时是否屏蔽本地麦克风人声。
  static Future<void> setAndroidScreenAudioSuppressMic(bool suppress) async {
    if (!Platform.isAndroid) return;
    try {
      await _screenShareChannel.invokeMethod<void>(
        'setSystemAudioSuppressMic',
        {'suppress': suppress},
      );
    } catch (_) {}
  }

  /// 监听 Android 系统级停止屏幕共享（例如状态栏投屏条点击停止），同步停止应用内共享。
  static Future<void> watchAndroidScreenShareStop(
    VoidCallback? onStopped,
  ) async {
    _onAndroidScreenShareStopped = onStopped;
    if (!Platform.isAndroid) return;
    if (!_screenShareHandlerBound) {
      _screenShareHandlerBound = true;
      _screenShareChannel.setMethodCallHandler((call) async {
        if (call.method == 'onSystemScreenShareStopped') {
          _onAndroidScreenShareStopped?.call();
        }
      });
    }
    if (onStopped != null) {
      try {
        await _screenShareChannel.invokeMethod<bool>('watchProjectionStop');
      } catch (_) {}
    }
  }

  /// 停止 Android 屏幕伴音内录。
  static Future<void> stopAndroidScreenSystemAudio() async {
    if (!Platform.isAndroid) return;
    try {
      await _screenShareChannel.invokeMethod<void>('stopSystemAudio');
    } catch (_) {}
  }

  static void _ensureNativeHandler() {
    if (_nativeHandlerBound) return;
    _nativeHandlerBound = true;
    _liveNativeChannel.setMethodCallHandler((call) async {
      if (call.method == 'onCallAudioChunk') {
        final handler = _callAudioHandler;
        final args = call.arguments;
        if (handler != null && args is Map) {
          final pcm = args['pcm'];
          final sr = (args['sampleRate'] as num?)?.toInt() ?? 48000;
          final ch = (args['channels'] as num?)?.toInt() ?? 2;
          if (pcm is Uint8List && pcm.isNotEmpty) {
            handler(pcm, sr, ch);
          }
        }
      }
    });
  }

  /// Windows 下参照 OBS 逻辑解析目标窗口真实发声进程与句柄（兼容 UWP CoreWindow 与多进程应用）。
  static Future<Map<String, dynamic>?> resolveWindowAudioTarget(
    String hwnd,
  ) async {
    if (!Platform.isWindows || hwnd.isEmpty || hwnd == '0') return null;
    try {
      final res = await _liveNativeChannel.invokeMethod<dynamic>(
        'resolveWindowAudioTarget',
        {'hwnd': hwnd},
      );
      if (res is Map) {
        return res.map((k, v) => MapEntry(k.toString(), v));
      }
    } catch (_) {}
    return null;
  }

  /// 启动全平台（Windows / Linux / Android / iOS / macOS）原生 RTMP 直通 WebRTC 轨道桥接：
  /// 由各平台原生侧解码后直接注入自定义 RTCVideoSource / RTCAudioSource，无需窗口采集或摄像头占位。
  static Future<({lk.LocalVideoTrack? video, lk.LocalAudioTrack? audio})?>
  startRtmpDirectStream({
    required int port,
    required String chatId,
    required bool wantVideo,
    required bool wantAudio,
    bool silentLocal = true,
    bool suppressMic = false,
  }) async {
    if (port <= 0 || chatId.isEmpty || (!wantVideo && !wantAudio)) return null;
    try {
      final raw = await _liveNativeChannel.invokeMethod<dynamic>(
        'startRtmpBridge',
        {
          'port': port,
          'chatId': chatId,
          'wantVideo': wantVideo,
          'wantAudio': wantAudio,
          'audioOnly': !wantVideo,
          'silentLocal': silentLocal,
          'suppressMic': suppressMic,
        },
      );
      if (raw is! Map) return null;
      final streamId = '${raw['streamId'] ?? ''}'.trim();
      final videoTrackId = '${raw['videoTrackId'] ?? ''}'.trim();
      final audioTrackId = '${raw['audioTrackId'] ?? ''}'.trim();
      if (streamId.isEmpty || (videoTrackId.isEmpty && audioTrackId.isEmpty)) {
        return null;
      }
      final stream = rtc_native.MediaStreamNative.fromMap({
        'streamId': streamId,
        'ownerTag': 'local',
        'audioTracks': [
          if (audioTrackId.isNotEmpty)
            {
              'id': audioTrackId,
              'label': audioTrackId,
              'kind': 'audio',
              'enabled': true,
              'settings': <String, dynamic>{},
            },
        ],
        'videoTracks': [
          if (videoTrackId.isNotEmpty)
            {
              'id': videoTrackId,
              'label': videoTrackId,
              'kind': 'video',
              'enabled': true,
              'settings': <String, dynamic>{},
            },
        ],
      });
      lk.LocalVideoTrack? video;
      if (stream.getVideoTracks().isNotEmpty) {
        final vt = stream.getVideoTracks().first;
        vt.enabled = true;
        // ignore: invalid_use_of_internal_member
        video = lk.LocalVideoTrack(
          lk.TrackSource.camera,
          stream,
          vt,
          const lk.CameraCaptureOptions(),
        );
      }
      lk.LocalAudioTrack? audio;
      if (stream.getAudioTracks().isNotEmpty) {
        final at = stream.getAudioTracks().first;
        at.enabled = true;
        // ignore: invalid_use_of_internal_member
        audio = lk.LocalAudioTrack(
          lk.TrackSource.screenShareAudio,
          stream,
          at,
          const lk.AudioCaptureOptions(
            noiseSuppression: false,
            echoCancellation: false,
            autoGainControl: false,
          ),
        );
      }
      return (video: video, audio: audio);
    } catch (_) {
      return null;
    }
  }

  /// 更新 Android / iOS / macOS 端 RTMP 伴音混流时的本地麦克风静音状态。
  static Future<void> setRtmpSuppressMic(bool suppress) async {
    if (!Platform.isAndroid && !Platform.isIOS && !Platform.isMacOS) return;
    try {
      await _liveNativeChannel.invokeMethod<void>('setRtmpSuppressMic', {
        'suppress': suppress,
      });
    } catch (_) {}
  }

  /// 停止全平台 RTMP 原生解码与 WebRTC 直通轨道桥接。
  static Future<void> stopRtmpBridge() async {
    try {
      await _liveNativeChannel.invokeMethod<void>('stopRtmpBridge');
    } catch (_) {}
  }

  /// 启动通话本地录音所需的 Windows 进程回环音频采集。
  static Future<bool> startCallRecordingLoopback(
    CallAudioChunkHandler onChunk,
  ) async {
    if (!Platform.isWindows) return false;
    _ensureNativeHandler();
    _callAudioHandler = onChunk;
    try {
      final ok = await _liveNativeChannel.invokeMethod<bool>(
        'startCallRecordingLoopback',
      );
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  /// 停止通话本地录音的 Windows 进程回环音频采集。
  static Future<void> stopCallRecordingLoopback() async {
    _callAudioHandler = null;
    if (!Platform.isWindows) return;
    try {
      await _liveNativeChannel.invokeMethod<void>('stopCallRecordingLoopback');
    } catch (_) {}
  }

  /// 启动全平台（Windows / Linux / Android / macOS / iOS）原生 50–60fps 视频轨直写录制，
  /// 直接挂载 WebRTC 底层视频轨渲染器零拷贝采集，不阻塞屏幕共享与 RTMP 推流。
  static Future<bool> startNativeVideoTrackRecord({
    required String trackKey,
    required String mediaTrackId,
    required String filePath,
    required int startMs,
    int targetFps = 60,
  }) async {
    if (trackKey.isEmpty || mediaTrackId.isEmpty || filePath.isEmpty) {
      return false;
    }
    try {
      final ok = await _liveNativeChannel.invokeMethod<bool>(
        'startNativeVideoTrackRecord',
        {
          'trackKey': trackKey,
          'mediaTrackId': mediaTrackId,
          'filePath': filePath,
          'startMs': startMs,
          'targetFps': targetFps,
        },
      );
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  /// 停止指定视频轨的原生直写录制并返回统计信息（帧数、分辨率与结束时间码）。
  static Future<Map<String, dynamic>?> stopNativeVideoTrackRecord(
    String trackKey,
  ) async {
    if (trackKey.isEmpty) return null;
    try {
      final res = await _liveNativeChannel.invokeMethod<dynamic>(
        'stopNativeVideoTrackRecord',
        {'trackKey': trackKey},
      );
      if (res is Map) {
        return res.map((k, v) => MapEntry(k.toString(), v));
      }
    } catch (_) {}
    return null;
  }

  /// 停止所有活跃的原生视频轨直写录制。
  static Future<void> stopAllNativeVideoTrackRecords() async {
    try {
      await _liveNativeChannel.invokeMethod<void>(
        'stopAllNativeVideoTrackRecords',
      );
    } catch (_) {}
  }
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

  /// 读取本机可用的摄像头列表。
  static Future<List<LiveAudioDevice>> listVideoInputs() async {
    try {
      final list = await lk.Hardware.instance.videoInputs();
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

  /// 根据通话设置构造摄像头采集参数（桌面端指定 deviceId，移动端兼容前后置切换）。
  static lk.CameraCaptureOptions buildCameraOptions(LiveCallSettings settings) {
    final lower = settings.camera.toLowerCase();
    final isBack =
        lower.contains('back') ||
        lower.contains('rear') ||
        lower.contains('environment') ||
        lower.contains('后置');
    return lk.CameraCaptureOptions(
      deviceId: settings.cameraId.isNotEmpty ? settings.cameraId : null,
      cameraPosition: isBack ? lk.CameraPosition.back : lk.CameraPosition.front,
    );
  }

  /// 切换当前摄像头设备；若摄像头已开启，直接无缝重启本地摄像头轨道。
  static Future<void> selectVideoInput(
    LiveAudioDevice? device, {
    lk.Room? room,
    lk.LocalParticipant? local,
    required LiveCallSettings settings,
    bool cameraActive = false,
  }) async {
    final opts = buildCameraOptions(
      settings.copyWith(
        cameraId: device?.id ?? '',
        camera: device?.label ?? '',
      ),
    );
    try {
      if (room != null && device != null && device.id.isNotEmpty) {
        final mediaDev = lk.MediaDevice(
          device.id,
          device.label.isNotEmpty ? device.label : device.id,
          'videoinput',
          null,
        );
        await room.setVideoInputDevice(mediaDev);
      }
    } catch (_) {}
    if (!cameraActive || local == null) return;
    final pub = local.getTrackPublicationBySource(lk.TrackSource.camera);
    final track = pub?.track;
    if (track is lk.LocalVideoTrack) {
      try {
        await track.restartTrack(opts);
      } catch (_) {}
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
  /// 传入 `width`/`height`/`bitrateKbps` 时按原画分辨率与码率上报，不做默认降分辨率压缩。
  static Future<({lk.LocalVideoTrack video, lk.LocalAudioTrack? audio})>
  createScreenAsCameraTrack({
    String? sourceId,
    bool captureSystemAudio = false,
    bool skipAudioTargetResolve = false,
    int? width,
    int? height,
    int? bitrateKbps,
    int maxFrameRate = 30,
  }) async {
    if (Platform.isAndroid) {
      // Android 14+ 要求先完成 MediaProjection 授权，再启动 mediaProjection 类型前台服务，否则会触发 SecurityException 闪退。
      // ignore: experimental_member_use
      final granted = await lk.Hardware.instance.requestCapturePermission();
      if (!granted) {
        throw StateError('screen_permission_denied');
      }
      await _screenShareChannel.invokeMethod<void>('startForeground');
    }

    String? resolvedAudioHwnd;
    if (Platform.isWindows &&
        captureSystemAudio &&
        !skipAudioTargetResolve &&
        sourceId != null &&
        sourceId.isNotEmpty &&
        sourceId != '0') {
      final target = await resolveWindowAudioTarget(sourceId);
      final candidate = (target?['resolvedHwnd'] as String?)?.trim() ?? '';
      if (candidate.isNotEmpty &&
          candidate != '0' &&
          candidate != sourceId &&
          target?['needsCustomBridge'] == true) {
        resolvedAudioHwnd = candidate;
      }
    }

    final hasCustomDims = (width ?? 0) >= 16 && (height ?? 0) >= 16;
    final targetBitrate = ((bitrateKbps ?? 4000).clamp(500, 20000)) * 1000;
    final params = hasCustomDims
        ? lk.VideoParameters(
            dimensions: lk.VideoDimensions(width!, height!),
            encoding: lk.VideoEncoding(
              maxBitrate: targetBitrate,
              maxFramerate: maxFrameRate.clamp(15, 60),
            ),
          )
        : lk.VideoParameters(
            dimensions: lk.VideoParametersPresets.screenShareH1080FPS30.dimensions,
            encoding: lk.VideoEncoding(
              maxBitrate: targetBitrate,
              maxFramerate: maxFrameRate.clamp(15, 60),
            ),
          );
    final options = lk.ScreenShareCaptureOptions(
      sourceId: sourceId,
      // Android 端系统伴音由 ScreenAudioMixer 通过 AudioPlaybackCapture 单独采集，绝不在 getDisplayMedia 中开启 audio 避免误开麦克风。
      captureScreenAudio: !Platform.isAndroid && captureSystemAudio && resolvedAudioHwnd == null,
      maxFrameRate: maxFrameRate.clamp(15, 60).toDouble(),
      params: params,
    );
    try {
      // ignore: invalid_use_of_internal_member
      final stream = await lk.LocalTrack.createStream(options);
      rtc.MediaStream? separateAudioStream;
      if (resolvedAudioHwnd != null) {
        try {
          await rtc.desktopCapturer.getSources(
            types: const [rtc.SourceType.Window],
          );
          final audioOpts = lk.ScreenShareCaptureOptions(
            sourceId: resolvedAudioHwnd,
            captureScreenAudio: true,
            maxFrameRate: 5,
          );
          // ignore: invalid_use_of_internal_member
          separateAudioStream = await lk.LocalTrack.createStream(audioOpts);
          for (final vt in separateAudioStream.getVideoTracks()) {
            await vt.stop();
          }
        } catch (_) {
          // 某些 UWP 子窗口无法单独作为屏幕源枚举时，自动回退直接采集原窗口进程树。
          separateAudioStream = null;
        }
      }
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
      final audioStream =
          (separateAudioStream != null &&
                  separateAudioStream.getAudioTracks().isNotEmpty)
              ? separateAudioStream
              : stream;
      final audioTracks = audioStream.getAudioTracks();
      if (captureSystemAudio && audioTracks.isNotEmpty) {
        // ignore: invalid_use_of_internal_member
        audio = lk.LocalAudioTrack(
          lk.TrackSource.screenShareAudio,
          audioStream,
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

  /// 停止 Android 屏幕共享前台服务与系统伴音内录。
  static Future<void> stopAndroidScreenShareService() async {
    if (!Platform.isAndroid) return;
    await stopAndroidScreenSystemAudio();
    try {
      await _screenShareChannel.invokeMethod<void>('stopForeground');
    } catch (_) {}
  }

  /// 列举桌面端可共享的显示器与窗口列表（供屏幕选择器展示缩略图）。
  static Future<List<rtc.DesktopCapturerSource>> listDesktopScreenSources() async {
    if (!isDesktop) return const [];
    try {
      final raw = await rtc.desktopCapturer.getSources(
        types: [rtc.SourceType.Screen, rtc.SourceType.Window],
        thumbnailSize: rtc.ThumbnailSize(360, 220),
      );
      return raw
          .where((src) => src.name.trim() != 'Yunhugram RTMP Stream')
          .toList();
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
