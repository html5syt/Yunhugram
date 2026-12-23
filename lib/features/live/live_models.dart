import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

/// 当前摄像头出流画面来源（优先级：外部推流 > 屏幕共享 > 摄像头）。
enum LiveVideoSource { none, camera, screenShare, rtmp }

/// 参与者网络信号质量等级（由 LiveKit 实时连接质量映射）。
enum LiveSignalQuality { unknown, poor, good, excellent }

/// 本机可选音频输入或输出设备。
class LiveAudioDevice {
  const LiveAudioDevice({
    required this.id,
    required this.label,
    required this.kind,
    this.isDefault = false,
  });

  final String id, label, kind;
  final bool isDefault;
}

/// 活跃群聊音视频房间摘要（对应 `POST /v1/group/live-room`）。
class LiveRoomInfo {
  const LiveRoomInfo({
    required this.roomId,
    required this.chatId,
    required this.title,
    this.chatType = 2,
    this.userId = '',
    this.createBy = '',
    this.nickname = '',
    this.avatarUrl = '',
    this.count = 1,
    this.status = 0,
    this.createTime = 0,
  });

  final String roomId, chatId, title, userId, createBy, nickname, avatarUrl;
  final int chatType, count, status, createTime;

  factory LiveRoomInfo.fromJson(Map<String, dynamic> map) => LiveRoomInfo(
    roomId: (map['roomId'] as String?) ?? '',
    chatId: (map['chatId'] as String?) ?? '',
    title: (map['title'] as String?)?.trim() ?? '',
    chatType: (map['chatType'] as num?)?.toInt() ?? 2,
    userId: (map['userId'] as String?) ?? '',
    createBy: (map['createBy'] as String?) ?? '',
    nickname: (map['nickname'] as String?) ?? '',
    avatarUrl: (map['avatarUrl'] as String?) ?? '',
    count: (map['count'] as num?)?.toInt() ?? 1,
    status: (map['status'] as num?)?.toInt() ?? 0,
    createTime: (map['createTime'] as num?)?.toInt() ?? 0,
  );
}

/// 通话房间内参与者状态与实时视频画面轨道。
class LiveParticipant {
  const LiveParticipant({
    required this.id,
    required this.name,
    this.avatar = '',
    this.muted = true,
    this.speaking = false,
    this.cameraOn = false,
    this.screenOn = false,
    this.isSelf = false,
    this.audioLevel = 0.0,
    this.signalQuality = LiveSignalQuality.excellent,
    this.connectionLost = false,
    this.videoTrack,
  });

  final String id, name, avatar;
  final bool muted, speaking, cameraOn, screenOn, isSelf, connectionLost;
  final double audioLevel;
  final LiveSignalQuality signalQuality;
  final lk.VideoTrack? videoTrack;

  bool get hasVideo => videoTrack != null || cameraOn || screenOn;

  LiveParticipant copyWith({
    String? name,
    String? avatar,
    bool? muted,
    bool? speaking,
    bool? cameraOn,
    bool? screenOn,
    double? audioLevel,
    LiveSignalQuality? signalQuality,
    bool? connectionLost,
    lk.VideoTrack? videoTrack,
    bool clearVideoTrack = false,
  }) => LiveParticipant(
    id: id,
    name: name ?? this.name,
    avatar: avatar ?? this.avatar,
    muted: muted ?? this.muted,
    speaking: speaking ?? this.speaking,
    cameraOn: cameraOn ?? this.cameraOn,
    screenOn: screenOn ?? this.screenOn,
    isSelf: isSelf,
    audioLevel: audioLevel ?? this.audioLevel,
    signalQuality: signalQuality ?? this.signalQuality,
    connectionLost: connectionLost ?? this.connectionLost,
    videoTrack: clearVideoTrack ? null : (videoTrack ?? this.videoTrack),
  );
}

/// 通话设置项（对应 Telegram 设置弹窗，支持真实扬声器、麦克风与噪音抑制切换）。
class LiveCallSettings {
  const LiveCallSettings({
    this.speakerId = '',
    this.speaker = '',
    this.microphoneId = '',
    this.microphone = '',
    this.cameraId = '',
    this.camera = '',
    this.speakerphoneOn = true,
    this.noiseSuppression = true,
    this.pushToTalk = false,
    this.shortcutKey = LogicalKeyboardKey.space,
    this.shortcutLabel = 'Space',
    this.releaseDelayMs = 20,
  });

  final String speakerId, speaker, microphoneId, microphone, cameraId, camera, shortcutLabel;
  final bool speakerphoneOn, noiseSuppression, pushToTalk;
  final LogicalKeyboardKey shortcutKey;
  final int releaseDelayMs;

  LiveCallSettings copyWith({
    String? speakerId,
    String? speaker,
    String? microphoneId,
    String? microphone,
    String? cameraId,
    String? camera,
    bool? speakerphoneOn,
    bool? noiseSuppression,
    bool? pushToTalk,
    LogicalKeyboardKey? shortcutKey,
    String? shortcutLabel,
    int? releaseDelayMs,
  }) => LiveCallSettings(
    speakerId: speakerId ?? this.speakerId,
    speaker: speaker ?? this.speaker,
    microphoneId: microphoneId ?? this.microphoneId,
    microphone: microphone ?? this.microphone,
    cameraId: cameraId ?? this.cameraId,
    camera: camera ?? this.camera,
    speakerphoneOn: speakerphoneOn ?? this.speakerphoneOn,
    noiseSuppression: noiseSuppression ?? this.noiseSuppression,
    pushToTalk: pushToTalk ?? this.pushToTalk,
    shortcutKey: shortcutKey ?? this.shortcutKey,
    shortcutLabel: shortcutLabel ?? this.shortcutLabel,
    releaseDelayMs: releaseDelayMs ?? this.releaseDelayMs,
  );
}

/// 单个房间对应的本地 RTMP 推流路由与实时音视频输入状态。
class RtmpRoomStatus {
  const RtmpRoomStatus({
    required this.chatId,
    required this.roomId,
    required this.serverUrl,
    required this.streamKey,
    this.publisherConnected = false,
    this.hasVideoInput = false,
    this.hasAudioInput = false,
    this.width = 0,
    this.height = 0,
    this.fps = 0,
    this.bitrateKbps = 0,
    this.videoFrames = 0,
    this.keyframes = 0,
    this.codec = '',
    this.audioCodec = '',
    this.audioSampleRate = 0,
    this.audioChannels = 0,
    this.audioLevel = 0.0,
  });

  final String chatId, roomId, serverUrl, streamKey, codec, audioCodec;
  final bool publisherConnected, hasVideoInput, hasAudioInput;
  final int width, height, bitrateKbps, videoFrames, keyframes;
  final int audioSampleRate, audioChannels;
  final double fps, audioLevel;

  factory RtmpRoomStatus.fromJson(Map<String, dynamic> map) {
    final connected = map['publisherConnected'] == true;
    final vFrames = (map['videoFrames'] as num?)?.toInt() ?? 0;
    final aFrames = (map['audioFrames'] as num?)?.toInt() ?? 0;
    return RtmpRoomStatus(
      chatId: (map['chatId'] as String?) ?? '',
      roomId: (map['roomId'] as String?) ?? '',
      serverUrl: (map['serverUrl'] as String?) ?? '',
      streamKey: (map['streamKey'] as String?) ?? '',
      publisherConnected: connected,
      hasVideoInput: map['hasVideoInput'] == true || (connected && vFrames > 0),
      hasAudioInput: map['hasAudioInput'] == true || (connected && aFrames > 0),
      width: (map['width'] as num?)?.toInt() ?? 0,
      height: (map['height'] as num?)?.toInt() ?? 0,
      fps: (map['fps'] as num?)?.toDouble() ?? 0,
      bitrateKbps: (map['bitrateKbps'] as num?)?.toInt() ?? 0,
      videoFrames: vFrames,
      keyframes: (map['keyframes'] as num?)?.toInt() ?? 0,
      codec: (map['codec'] as String?) ?? '',
      audioCodec: (map['audioCodec'] as String?) ?? '',
      audioSampleRate: (map['audioSampleRate'] as num?)?.toInt() ?? 0,
      audioChannels: (map['audioChannels'] as num?)?.toInt() ?? 0,
      audioLevel: ((map['audioLevel'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0),
    );
  }
}

/// 本地 Rust 单端口 RTMP 服务全局状态。
class RtmpServerStatus {
  const RtmpServerStatus({
    this.running = false,
    this.bindIp = '127.0.0.1',
    this.requestedPort = 0,
    this.boundPort = 0,
    this.bridgePort = 0,
    this.portAdjusted = false,
    this.portNotice = '',
    this.bitrateKbps = 2500,
    this.hwaccel = 'auto',
    this.decodeThreads = 0,
    this.lowLatency = true,
    this.bufferMs = 0,
    this.maxFps = 0,
    this.scalePreset = 'source',
    this.localAudioMute = true,
    this.activeCallCount = 0,
    this.rooms = const [],
  });

  final bool running, portAdjusted, lowLatency, localAudioMute;
  final String bindIp, portNotice, hwaccel, scalePreset;
  final int requestedPort,
      boundPort,
      bridgePort,
      bitrateKbps,
      decodeThreads,
      bufferMs,
      maxFps,
      activeCallCount;
  final List<RtmpRoomStatus> rooms;

  RtmpRoomStatus? roomFor(String chatId) {
    for (final r in rooms) {
      if (r.chatId == chatId) return r;
    }
    return null;
  }

  factory RtmpServerStatus.fromJson(Map<String, dynamic> map) =>
      RtmpServerStatus(
        running: map['running'] == true,
        bindIp: (map['bindIp'] as String?) ?? '127.0.0.1',
        requestedPort: (map['requestedPort'] as num?)?.toInt() ?? 0,
        boundPort: (map['boundPort'] as num?)?.toInt() ?? 0,
        bridgePort: (map['bridgePort'] as num?)?.toInt() ?? 0,
        portAdjusted: map['portAdjusted'] == true,
        portNotice: (map['portNotice'] as String?) ?? '',
        bitrateKbps: (map['bitrateKbps'] as num?)?.toInt() ?? 2500,
        hwaccel: (map['hwaccel'] as String?) ?? 'auto',
        decodeThreads: (map['decodeThreads'] as num?)?.toInt() ?? 0,
        lowLatency: map['lowLatency'] != false,
        bufferMs: (map['bufferMs'] as num?)?.toInt() ?? 0,
        maxFps: (map['maxFps'] as num?)?.toInt() ?? 0,
        scalePreset: (map['scalePreset'] as String?) ?? 'source',
        localAudioMute: map['localAudioMute'] != false,
        activeCallCount: (map['activeCallCount'] as num?)?.toInt() ?? 0,
        rooms: [
          for (final item in (map['rooms'] as List? ?? const []))
            if (item is Map<String, dynamic>) RtmpRoomStatus.fromJson(item),
        ],
      );
}

/// 聊天记录中解析出的语音/视频通话消息结构（contentType == 13）。
typedef ChatCallInfo = ({
  String roomId,
  String title,
  String statusText,
  bool isVideo,
});

/// 从云湖 `contentType == 13` 的协议字段与 JSON 内容中解析语音/视频通话卡片信息。
ChatCallInfo? parseChatCallInfo(
  int contentType,
  Map<String, dynamic>? content, {
  String msgId = '',
}) {
  if (contentType != 13 || content == null) return null;
  // 云湖协议中 contentType=13 的 msgId 即房间标识，roomName 为通话显示标题。
  final roomName = (content['roomName'] as String?)?.trim() ?? '';
  var roomId = (content['roomId'] as String?)?.trim() ?? '';
  var statusText = (content['callStatusText'] as String?)?.trim() ?? '';
  final tip = (content['tip'] as String?)?.trim() ?? '';
  final rawText = (content['text'] as String?)?.trim() ?? '';
  var title = roomName;
  var isVideo = false;

  if (rawText.startsWith('{')) {
    try {
      final decoded = jsonDecode(rawText);
      if (decoded is Map<String, dynamic>) {
        final liveType = (decoded['liveType'] as String?)?.trim() ?? '';
        final liveStatus = (decoded['liveStatusText'] as String?)?.trim() ?? '';
        final jsonRoomId = (decoded['roomId'] as String?)?.trim() ?? '';
        final jsonRoomName = (decoded['roomName'] as String?)?.trim() ?? '';
        if (liveType.isNotEmpty) {
          title = liveType;
        } else if (title.isEmpty && jsonRoomName.isNotEmpty) {
          title = jsonRoomName;
        }
        if (statusText.isEmpty && liveStatus.isNotEmpty) {
          statusText = liveStatus;
        }
        if (roomId.isEmpty && jsonRoomId.isNotEmpty) roomId = jsonRoomId;
      }
    } on FormatException {
      // 非标准结构内容按纯文本回退。
    }
  } else if (rawText.isNotEmpty && title.isEmpty) {
    title = rawText;
  }

  if (roomId.isEmpty && msgId.trim().isNotEmpty) {
    roomId = msgId.trim();
  }
  if (title.isEmpty) {
    title = tip.isNotEmpty ? tip : '语音通话';
  }
  if (title.contains('视频') || title.toLowerCase().contains('video')) {
    isVideo = true;
  }
  if (statusText.isEmpty) {
    statusText = tip.isNotEmpty && tip != title ? tip : '点击加入音视频通话';
  }
  return (
    roomId: roomId,
    title: title,
    statusText: statusText,
    isVideo: isVideo,
  );
}
