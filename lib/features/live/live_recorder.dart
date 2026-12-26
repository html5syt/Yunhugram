import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:livekit_client/livekit_client.dart' as lk;

import '../../core/client.dart';
import '../settings/recording_merge_manager.dart';
import 'live_media.dart';
import 'live_models.dart';
import 'live_record_dialog.dart';

/// 挂断/结束通话后的自动合并请求参数（支持在独立通话窗口退出前通过 IPC 交由主窗口后台合成并展示悬浮窗）。
class LiveAutoMergeRequest {
  const LiveAutoMergeRequest({
    required this.manifestPath,
    required this.sessionDir,
    required this.format,
    required this.singleTrack,
    required this.resolution,
    this.fps = 60,
  });

  final String manifestPath;
  final String sessionDir;
  final String format;
  final bool singleTrack;
  final String resolution;
  final int fps;

  Map<String, dynamic> toJson() => {
    'manifestPath': manifestPath,
    'sessionDir': sessionDir,
    'format': format,
    'singleTrack': singleTrack,
    'resolution': resolution,
    'fps': fps,
  };
}

/// 停止录制后的结果摘要（保留原始会话目录与可选自动合并产物路径）。
class LiveRecordStopResult {
  const LiveRecordStopResult({
    required this.manifestPath,
    required this.sessionDir,
    this.mergedPath,
    this.mergeError,
  });

  final String manifestPath;
  final String sessionDir;
  final String? mergedPath;
  final String? mergeError;
}

class _ParticipantSnapshot {
  const _ParticipantSnapshot({
    required this.name,
    required this.avatar,
    required this.speaking,
    required this.muted,
    required this.videoTrackId,
  });

  final String name;
  final String avatar;
  final bool speaking;
  final bool muted;
  final String? videoTrackId;
}

/// 通话分轨录制协调器：
/// - 独立采集每位参与者的活跃视频轨（原始分辨率，JPEG 直接透传免二次编码）；
/// - 独立写入音频轨并记录带统一时间码的全部房间状态事件与头像；
/// - 挂断后按用户配置触发自动合并，且绝不删除原始分轨与操作记录文件。
class LiveCallRecorder {
  LiveCallRecorder({
    required this.client,
    this.onAutoMergeRequested,
  });

  final CoreClient client;
  final void Function(LiveAutoMergeRequest req)? onAutoMergeRequested;

  bool _recording = false;
  bool _recordingVideo = false;
  bool _pushingAudio = false;
  bool _capturingTracks = false;
  int _inFlightVideoPushes = 0;
  String _manifestPath = '';
  String _sessionDir = '';
  LiveRecordConfig? _activeConfig;
  LiveRecordConfig? _pendingAutoMergeConfig;
  String _pendingAutoMergeManifest = '';

  final BytesBuilder _audioBuffer = BytesBuilder(copy: false);
  int _audioSampleRate = 48000;
  int _audioChannels = 2;

  Timer? _trackCaptureTimer;
  String _lastTitle = '';
  String _lastFocusedId = '';
  final Map<String, _ParticipantSnapshot> _snapshots = {};
  final Map<String, ({String userId, String userName, String source, lk.VideoTrack track})>
      _activeVideoTracks = {};
  final Set<String> _nativeVideoTrackIds = {};
  final Set<String> _nativeVideoStarting = {};
  final Set<String> _cachedAvatarIds = {};
  final Set<String> _avatarInFlight = {};

  bool get recording => _recording;
  bool get recordingVideo => _recordingVideo;
  String get manifestPath => _manifestPath;
  String get sessionDir => _sessionDir;
  bool get hasPendingAutoMerge =>
      _pendingAutoMergeConfig != null && _pendingAutoMergeManifest.isNotEmpty;

  Future<bool> start({
    required LiveRecordConfig config,
    required List<LiveParticipant> participants,
    required String roomTitle,
    String? focusedUserId,
  }) async {
    if (_recording) return false;
    final title = config.title.trim().isNotEmpty ? config.title.trim() : roomTitle.trim();
    try {
      final res = await client.request('callRecordStart', {
        'path': config.savePath,
        'title': title,
        'recordVideo': config.recordVideo,
        'landscape': config.landscape,
      });
      _recording = true;
      _recordingVideo = config.recordVideo;
      _activeConfig = config;
      _manifestPath = (res['manifestPath'] as String?) ?? (res['path'] as String?) ?? '';
      _sessionDir = (res['sessionDir'] as String?) ?? '';
      _lastTitle = title;
      _lastFocusedId = focusedUserId ?? '';
      _snapshots.clear();
      _activeVideoTracks.clear();
      _nativeVideoTrackIds.clear();
      _nativeVideoStarting.clear();
      _cachedAvatarIds.clear();
      _avatarInFlight.clear();

      await client.request('callRecordSyncRoom', {
        'title': title,
        'focusedUserId': _lastFocusedId,
        'participants': [
          for (final p in participants)
            {
              'userId': p.id,
              'name': p.name,
              'avatarUrl': p.avatar,
            },
        ],
      });
      syncRoomState(
        participants: participants,
        roomTitle: title,
        focusedUserId: focusedUserId,
      );

      await LiveMediaBridge.startCallRecordingLoopback((pcm, sr, ch) {
        unawaited(pushAudio(pcm, sampleRate: sr, channels: ch));
      });

      if (_recordingVideo) {
        _trackCaptureTimer?.cancel();
        _trackCaptureTimer = Timer.periodic(
          const Duration(milliseconds: 16),
          (_) => unawaited(_captureAllVideoTracks()),
        );
      }
      return true;
    } catch (_) {
      _recording = false;
      _recordingVideo = false;
      _activeConfig = null;
      return false;
    }
  }

  /// 同步房间成员动态变化：增删轨道、说话状态、静音状态、焦点切换、标题修改与头像缓存。
  void syncRoomState({
    required List<LiveParticipant> participants,
    required String roomTitle,
    String? focusedUserId,
  }) {
    if (!_recording) return;
    final cleanTitle = roomTitle.trim();
    if (cleanTitle.isNotEmpty && cleanTitle != _lastTitle) {
      _lastTitle = cleanTitle;
      unawaited(_emitEvent('title_change', valueText: cleanTitle));
    }
    final focus = focusedUserId ?? '';
    if (focus != _lastFocusedId) {
      _lastFocusedId = focus;
      unawaited(_emitEvent('focus_change', userId: focus));
    }

    final currentIds = <String>{};
    final nextTracks =
        <String, ({String userId, String userName, String source, lk.VideoTrack track})>{};

    for (final p in participants) {
      currentIds.add(p.id);
      if (p.avatar.isNotEmpty &&
          !_cachedAvatarIds.contains(p.id) &&
          _avatarInFlight.add(p.id)) {
        unawaited(_cacheAvatar(p.id, p.name, p.avatar));
      }
      final track = p.videoTrack;
      String? tid;
      if (_recordingVideo && track != null && !track.muted) {
        final source = p.screenOn ? 'screen' : 'camera';
        final sid = track.sid?.trim();
        tid = (sid != null && sid.isNotEmpty) ? 'v_$sid' : 'v_${p.id}_$source';
        nextTracks[tid] = (
          userId: p.id,
          userName: p.name,
          source: source,
          track: track,
        );
      }

      final prev = _snapshots[p.id];
      if (prev == null) {
        unawaited(_emitEvent('member_join', userId: p.id, userName: p.name, valueBool: true));
        if (p.speaking) {
          unawaited(_emitEvent('speaking', userId: p.id, userName: p.name, valueBool: true));
        }
        if (p.muted) {
          unawaited(_emitEvent('mute', userId: p.id, userName: p.name, valueBool: true));
        }
      } else {
        if (prev.speaking != p.speaking) {
          unawaited(_emitEvent(
            'speaking',
            userId: p.id,
            userName: p.name,
            valueBool: p.speaking,
          ));
        }
        if (prev.muted != p.muted) {
          unawaited(_emitEvent(
            'mute',
            userId: p.id,
            userName: p.name,
            valueBool: p.muted,
          ));
        }
      }
      _snapshots[p.id] = _ParticipantSnapshot(
        name: p.name,
        avatar: p.avatar,
        speaking: p.speaking,
        muted: p.muted,
        videoTrackId: tid,
      );
    }

    // 处理离开房间的成员
    final leftIds = _snapshots.keys.where((id) => !currentIds.contains(id)).toList();
    for (final id in leftIds) {
      final old = _snapshots.remove(id);
      unawaited(_emitEvent(
        'member_leave',
        userId: id,
        userName: old?.name ?? '',
        valueBool: false,
      ));
    }

    // 关闭已移除或静音的视频轨，保持动态增删轨道语义精确
    final removedTracks =
        _activeVideoTracks.keys.where((k) => !nextTracks.containsKey(k)).toList();
    for (final tid in removedTracks) {
      _activeVideoTracks.remove(tid);
      if (_nativeVideoTrackIds.remove(tid)) {
        unawaited(_stopNativeVideoTrack(tid));
      } else {
        unawaited(
          client.request('callRecordCloseTrack', {'trackId': tid, 'kind': 'video'}).catchError((_) => <String, dynamic>{}),
        );
      }
    }
    _activeVideoTracks
      ..clear()
      ..addAll(nextTracks);

    // 全平台优先将活跃视频轨挂载到原生 50–60fps 零拷贝直写管线，彻底避免 Dart captureFrame PNG 软编拖慢推流
    if (_recordingVideo) {
      for (final entry in nextTracks.entries) {
        final tid = entry.key;
        if (_nativeVideoTrackIds.contains(tid) ||
            _nativeVideoStarting.contains(tid)) {
          continue;
        }
        final mediaTrackId = entry.value.track.mediaStreamTrack.id ?? '';
        if (mediaTrackId.isEmpty) continue;
        _nativeVideoStarting.add(tid);
        unawaited(_startNativeVideoTrack(tid, mediaTrackId, entry.value));
      }
    }
  }

  Future<void> _startNativeVideoTrack(
    String tid,
    String mediaTrackId,
    ({String userId, String userName, String source, lk.VideoTrack track}) info,
  ) async {
    try {
      if (!_recording || !_recordingVideo) return;
      final openRes = await client.request('callRecordOpenNativeVideoTrack', {
        'trackId': tid,
        'userId': info.userId,
        'userName': info.userName,
        'source': info.source,
      });
      if (!_recording || openRes['ok'] != true) return;
      final filePath = (openRes['filePath'] as String?)?.trim() ?? '';
      final startMs = (openRes['startMs'] as num?)?.toInt() ?? 0;
      if (filePath.isEmpty) return;
      final started = await LiveMediaBridge.startNativeVideoTrackRecord(
        trackKey: tid,
        mediaTrackId: mediaTrackId,
        filePath: filePath,
        startMs: startMs,
        targetFps: 60,
      );
      if (started && _recording) {
        _nativeVideoTrackIds.add(tid);
      } else {
        await client
            .request('callRecordCloseNativeVideoTrack', {'trackId': tid})
            .catchError((_) => <String, dynamic>{});
      }
    } catch (_) {
    } finally {
      _nativeVideoStarting.remove(tid);
    }
  }

  Future<void> _stopNativeVideoTrack(String tid) async {
    try {
      final stats = await LiveMediaBridge.stopNativeVideoTrackRecord(tid);
      await client
          .request('callRecordCloseNativeVideoTrack', {
            'trackId': tid,
            'frameCount': (stats?['frameCount'] as num?)?.toInt() ?? 0,
            'lastMs': (stats?['lastMs'] as num?)?.toInt() ?? 0,
            'width': (stats?['width'] as num?)?.toInt() ?? 0,
            'height': (stats?['height'] as num?)?.toInt() ?? 0,
          })
          .catchError((_) => <String, dynamic>{});
    } catch (_) {}
  }

  Future<void> pushAudio(
    Uint8List pcmBytes, {
    int sampleRate = 48000,
    int channels = 2,
  }) async {
    if (!_recording || pcmBytes.isEmpty) return;
    _audioSampleRate = sampleRate;
    _audioChannels = channels;
    _audioBuffer.add(pcmBytes);
    await _drainAudioBuffer();
  }

  Future<void> _drainAudioBuffer({bool force = false}) async {
    if (_pushingAudio) return;
    _pushingAudio = true;
    try {
      while (_audioBuffer.isNotEmpty && (force || _recording)) {
        final chunk = _audioBuffer.takeBytes();
        if (chunk.isEmpty) break;
        await client.request('callRecordPushAudio', {
          'trackId': 'room_audio',
          'source': 'room_mix',
          'pcmBase64': base64Encode(chunk),
          'sampleRate': _audioSampleRate,
          'channels': _audioChannels,
        });
      }
    } catch (_) {
    } finally {
      _pushingAudio = false;
    }
  }

  void _dispatchVideoPush(Map<String, dynamic> payload) {
    _inFlightVideoPushes++;
    unawaited(
      client
          .request('callRecordPushVideo', payload)
          .catchError((_) => <String, dynamic>{})
          .whenComplete(() {
            if (_inFlightVideoPushes > 0) _inFlightVideoPushes--;
          }),
    );
  }

  Future<void> _captureAllVideoTracks() async {
    if (!_recording || !_recordingVideo || _capturingTracks) return;
    if (_activeVideoTracks.isEmpty || _inFlightVideoPushes >= 2) return;
    _capturingTracks = true;
    try {
      final entries = _activeVideoTracks.entries.toList(growable: false);
      for (final entry in entries) {
        if (!_recording || _inFlightVideoPushes >= 2) break;
        final tid = entry.key;
        // 已挂载 Windows 原生 60fps 直写器的轨道跳过 Dart 轮询采集，避免双重开销与竞争
        if (_nativeVideoTrackIds.contains(tid) ||
            _nativeVideoStarting.contains(tid)) {
          continue;
        }
        final info = entry.value;
        try {
          final rawBuf = await info.track.mediaStreamTrack.captureFrame();
          final bytes = rawBuf.asUint8List();
          if (bytes.length < 16 || !_recording) continue;
          // 已是 JPEG 直接原样透传写入，避免二次编码损耗
          if (bytes[0] == 0xff && bytes[1] == 0xd8) {
            _dispatchVideoPush({
              'trackId': tid,
              'userId': info.userId,
              'userName': info.userName,
              'source': info.source,
              'jpegBase64': base64Encode(bytes),
            });
          } else if (bytes[0] == 0x89 &&
              bytes[1] == 0x50 &&
              bytes[2] == 0x4e &&
              bytes[3] == 0x47) {
            // 桌面端 captureFrame 通常直接返回 PNG：透传给 Rust 原生解码并高质保存，避免 Dart 解出 8MB RGBA 拖慢帧率
            _dispatchVideoPush({
              'trackId': tid,
              'userId': info.userId,
              'userName': info.userName,
              'source': info.source,
              'pngBase64': base64Encode(bytes),
            });
          } else {
            final codec = await ui.instantiateImageCodec(bytes);
            final frame = await codec.getNextFrame();
            final img = frame.image;
            final rgba = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
            final w = img.width;
            final h = img.height;
            img.dispose();
            codec.dispose();
            if (rgba != null && _recording) {
              _dispatchVideoPush({
                'trackId': tid,
                'userId': info.userId,
                'userName': info.userName,
                'source': info.source,
                'width': w,
                'height': h,
                'rgbaBase64': base64Encode(rgba.buffer.asUint8List()),
              });
            }
          }
        } catch (_) {}
      }
    } finally {
      _capturingTracks = false;
    }
  }

  Future<void> _cacheAvatar(String userId, String name, String url) async {
    final trimmed = url.trim();
    if (!_recording || trimmed.isEmpty) {
      _avatarInFlight.remove(userId);
      return;
    }
    try {
      Uint8List? rawBytes;
      final isHttp =
          trimmed.startsWith('http://') || trimmed.startsWith('https://');
      final localFile = !isHttp ? File(trimmed) : null;
      if (localFile != null && await localFile.exists()) {
        rawBytes = await localFile.readAsBytes();
      } else {
        final resolvedUrl = isHttp
            ? trimmed
            : 'https://chat-img.jwznb.com/${trimmed.startsWith('/') ? trimmed.substring(1) : trimmed}';
        // 优先走 Rust 核心 HTTP 客户端下载（自动复用代理、TLS 与云湖图床 Referer），确保头像及时保存到 avatars/。
        try {
          final res = await client.request('callRecordFetchAvatar', {
            'userId': userId,
            'name': name,
            'avatarUrl': resolvedUrl,
          });
          if (res['ok'] == true &&
              (res['isJpeg'] == true || res['isSupported'] == true)) {
            _cachedAvatarIds.add(userId);
            return;
          }
          final rawB64 = (res['rawBase64'] as String?) ?? '';
          if (rawB64.isNotEmpty) {
            rawBytes = base64Decode(rawB64);
          }
        } catch (_) {}

        // 若核心下载失败（如特殊网络环境），使用带云湖 Referer 的 Dart HttpClient 兜底下载。
        if (rawBytes == null && _recording) {
          final http = HttpClient()
            ..connectionTimeout = const Duration(seconds: 12);
          try {
            final req = await http.getUrl(Uri.parse(resolvedUrl));
            req.headers.set('User-Agent', 'Mozilla/5.0 Yunhugram');
            if (resolvedUrl.contains('jwznb.com') ||
                resolvedUrl.contains('jwzhd.com')) {
              req.headers.set('Referer', 'http://myapp.jwznb.com');
            }
            final resp = await req.close();
            if (resp.statusCode >= 200 && resp.statusCode < 300) {
              final builder = BytesBuilder(copy: false);
              await for (final chunk in resp) {
                builder.add(chunk);
              }
              rawBytes = builder.takeBytes();
            }
          } catch (_) {
          } finally {
            http.close(force: true);
          }
        }
      }
      if (rawBytes == null || rawBytes.length < 16 || !_recording) return;
      if (rawBytes[0] == 0xff && rawBytes[1] == 0xd8) {
        final saved = await client.request('callRecordSaveAvatar', {
          'userId': userId,
          'name': name,
          'avatarUrl': trimmed,
          'jpegBase64': base64Encode(rawBytes),
        });
        if (saved['ok'] == true) _cachedAvatarIds.add(userId);
      } else {
        final codec = await ui.instantiateImageCodec(
          rawBytes,
          targetWidth: 160,
          targetHeight: 160,
        );
        final frame = await codec.getNextFrame();
        final img = frame.image;
        final rgba = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
        final w = img.width;
        final h = img.height;
        img.dispose();
        codec.dispose();
        if (rgba != null && _recording) {
          final saved = await client.request('callRecordSaveAvatar', {
            'userId': userId,
            'name': name,
            'avatarUrl': trimmed,
            'width': w,
            'height': h,
            'rgbaBase64': base64Encode(rgba.buffer.asUint8List()),
          });
          if (saved['ok'] == true) _cachedAvatarIds.add(userId);
        }
      }
    } catch (_) {
    } finally {
      _avatarInFlight.remove(userId);
    }
  }

  Future<void> _emitEvent(
    String kind, {
    String userId = '',
    String userName = '',
    String trackId = '',
    bool? valueBool,
    String valueText = '',
  }) async {
    if (!_recording) return;
    try {
      await client.request('callRecordEvent', {
        'kind': kind,
        'userId': userId,
        'userName': userName,
        'trackId': trackId,
        'valueBool': valueBool,
        'valueText': valueText,
      });
    } catch (_) {}
  }

  /// 停止录制并写入完整操作记录；若 `fromHangup` 为真且开启了自动合并，则自动合并并保留原始文件。
  Future<LiveRecordStopResult?> stop({bool fromHangup = false}) async {
    if (!_recording) {
      if (fromHangup && hasPendingAutoMerge) {
        return _runPendingAutoMerge();
      }
      return null;
    }
    final cfg = _activeConfig;
    final savedManifest = _manifestPath;
    final savedDir = _sessionDir;
    _recording = false;
    _recordingVideo = false;
    _activeConfig = null;
    _trackCaptureTimer?.cancel();
    _trackCaptureTimer = null;
    await LiveMediaBridge.stopCallRecordingLoopback();

    // 先安全停止并刷新所有 Windows 原生高帧率视频轨，确保帧数与结束时间码完整回填
    final nativeIds = _nativeVideoTrackIds.toList(growable: false);
    _nativeVideoTrackIds.clear();
    _nativeVideoStarting.clear();
    for (final tid in nativeIds) {
      await _stopNativeVideoTrack(tid);
    }
    await LiveMediaBridge.stopAllNativeVideoTrackRecords();

    final deadline = DateTime.now().add(const Duration(milliseconds: 600));
    while ((_pushingAudio || _capturingTracks || _inFlightVideoPushes > 0) &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
    await _drainAudioBuffer(force: true);

    String finalManifest = savedManifest;
    String finalDir = savedDir;
    try {
      final res = await client.request('callRecordStop', const {});
      final m = (res['manifestPath'] as String?)?.trim() ?? '';
      final d = (res['sessionDir'] as String?)?.trim() ?? '';
      if (m.isNotEmpty) finalManifest = m;
      if (d.isNotEmpty) finalDir = d;
    } catch (_) {}

    _manifestPath = '';
    _sessionDir = '';
    _snapshots.clear();
    _activeVideoTracks.clear();

    if (cfg != null && cfg.autoMerge && finalManifest.isNotEmpty) {
      if (fromHangup) {
        return _executeMerge(finalManifest, finalDir, cfg);
      }
      _pendingAutoMergeConfig = cfg;
      _pendingAutoMergeManifest = finalManifest;
    }
    return LiveRecordStopResult(
      manifestPath: finalManifest,
      sessionDir: finalDir,
    );
  }

  Future<LiveRecordStopResult?> _runPendingAutoMerge() async {
    final cfg = _pendingAutoMergeConfig;
    final manifest = _pendingAutoMergeManifest;
    _pendingAutoMergeConfig = null;
    _pendingAutoMergeManifest = '';
    if (cfg == null || manifest.isEmpty) return null;
    final dir = File(manifest).parent.path;
    return _executeMerge(manifest, dir, cfg);
  }

  Future<LiveRecordStopResult> _executeMerge(
    String manifestPath,
    String sessionDir,
    LiveRecordConfig cfg,
  ) async {
    final req = LiveAutoMergeRequest(
      manifestPath: manifestPath,
      sessionDir: sessionDir,
      format: cfg.mergeFormat,
      singleTrack: cfg.mergeSingleTrack,
      resolution: cfg.mergeResolution,
      fps: 60,
    );
    if (onAutoMergeRequested != null) {
      onAutoMergeRequested!(req);
      return LiveRecordStopResult(
        manifestPath: manifestPath,
        sessionDir: sessionDir,
      );
    }
    final ok = await RecordingMergeManager.instance.startMerge(
      client: client,
      manifestPath: manifestPath,
      format: cfg.mergeFormat,
      singleTrack: cfg.mergeSingleTrack,
      resolution: cfg.mergeResolution,
      fps: 60,
      startMinimized: true,
    );
    return LiveRecordStopResult(
      manifestPath: manifestPath,
      sessionDir: sessionDir,
      mergeError: ok ? null : RecordingMergeManager.instance.error,
    );
  }
}
