import 'dart:convert';

import 'package:flutter/services.dart';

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

/// 通话房间内参与者状态。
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
  });

  final String id, name, avatar;
  final bool muted, speaking, cameraOn, screenOn, isSelf;

  LiveParticipant copyWith({
    String? name,
    String? avatar,
    bool? muted,
    bool? speaking,
    bool? cameraOn,
    bool? screenOn,
  }) => LiveParticipant(
    id: id,
    name: name ?? this.name,
    avatar: avatar ?? this.avatar,
    muted: muted ?? this.muted,
    speaking: speaking ?? this.speaking,
    cameraOn: cameraOn ?? this.cameraOn,
    screenOn: screenOn ?? this.screenOn,
    isSelf: isSelf,
  );
}

/// 通话设置项（对应 Telegram 设置弹窗，已移除云湖不支持的三项开关）。
class LiveCallSettings {
  const LiveCallSettings({
    this.speaker = '',
    this.microphone = '',
    this.noiseSuppression = true,
    this.pushToTalk = false,
    this.shortcutKey = LogicalKeyboardKey.space,
    this.shortcutLabel = 'Space',
    this.releaseDelayMs = 20,
  });

  final String speaker, microphone, shortcutLabel;
  final bool noiseSuppression, pushToTalk;
  final LogicalKeyboardKey shortcutKey;
  final int releaseDelayMs;

  LiveCallSettings copyWith({
    String? speaker,
    String? microphone,
    bool? noiseSuppression,
    bool? pushToTalk,
    LogicalKeyboardKey? shortcutKey,
    String? shortcutLabel,
    int? releaseDelayMs,
  }) => LiveCallSettings(
    speaker: speaker ?? this.speaker,
    microphone: microphone ?? this.microphone,
    noiseSuppression: noiseSuppression ?? this.noiseSuppression,
    pushToTalk: pushToTalk ?? this.pushToTalk,
    shortcutKey: shortcutKey ?? this.shortcutKey,
    shortcutLabel: shortcutLabel ?? this.shortcutLabel,
    releaseDelayMs: releaseDelayMs ?? this.releaseDelayMs,
  );
}

/// 单个房间对应的本地 RTMP 推流路由与实时状态。
class RtmpRoomStatus {
  const RtmpRoomStatus({
    required this.chatId,
    required this.roomId,
    required this.serverUrl,
    required this.streamKey,
    this.publisherConnected = false,
    this.width = 0,
    this.height = 0,
    this.fps = 0,
    this.bitrateKbps = 0,
    this.videoFrames = 0,
    this.keyframes = 0,
    this.codec = '',
  });

  final String chatId, roomId, serverUrl, streamKey, codec;
  final bool publisherConnected;
  final int width, height, bitrateKbps, videoFrames, keyframes;
  final double fps;

  factory RtmpRoomStatus.fromJson(Map<String, dynamic> map) => RtmpRoomStatus(
    chatId: (map['chatId'] as String?) ?? '',
    roomId: (map['roomId'] as String?) ?? '',
    serverUrl: (map['serverUrl'] as String?) ?? '',
    streamKey: (map['streamKey'] as String?) ?? '',
    publisherConnected: map['publisherConnected'] == true,
    width: (map['width'] as num?)?.toInt() ?? 0,
    height: (map['height'] as num?)?.toInt() ?? 0,
    fps: (map['fps'] as num?)?.toDouble() ?? 0,
    bitrateKbps: (map['bitrateKbps'] as num?)?.toInt() ?? 0,
    videoFrames: (map['videoFrames'] as num?)?.toInt() ?? 0,
    keyframes: (map['keyframes'] as num?)?.toInt() ?? 0,
    codec: (map['codec'] as String?) ?? '',
  );
}

/// 本地 Rust 单端口 RTMP 服务全局状态。
class RtmpServerStatus {
  const RtmpServerStatus({
    this.running = false,
    this.bindIp = '127.0.0.1',
    this.requestedPort = 0,
    this.boundPort = 0,
    this.bitrateKbps = 2500,
    this.activeCallCount = 0,
    this.rooms = const [],
  });

  final bool running;
  final String bindIp;
  final int requestedPort, boundPort, bitrateKbps, activeCallCount;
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
        bitrateKbps: (map['bitrateKbps'] as num?)?.toInt() ?? 2500,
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
ChatCallInfo? parseChatCallInfo(int contentType, Map<String, dynamic>? content) {
  if (contentType != 13 || content == null) return null;
  var roomId = (content['roomName'] as String?)?.trim() ?? '';
  var statusText = (content['callStatusText'] as String?)?.trim() ?? '';
  final tip = (content['tip'] as String?)?.trim() ?? '';
  final rawText = (content['text'] as String?)?.trim() ?? '';
  var title = '';
  var isVideo = false;

  if (rawText.startsWith('{')) {
    try {
      final decoded = jsonDecode(rawText);
      if (decoded is Map<String, dynamic>) {
        final liveType = (decoded['liveType'] as String?)?.trim() ?? '';
        final liveStatus = (decoded['liveStatusText'] as String?)?.trim() ?? '';
        final jsonRoom = (decoded['roomId'] as String?)?.trim() ??
            (decoded['roomName'] as String?)?.trim() ??
            '';
        if (liveType.isNotEmpty) title = liveType;
        if (statusText.isEmpty && liveStatus.isNotEmpty) {
          statusText = liveStatus;
        }
        if (roomId.isEmpty && jsonRoom.isNotEmpty) roomId = jsonRoom;
      }
    } on FormatException {
      // 非标准结构内容按纯文本回退。
    }
  } else if (rawText.isNotEmpty && title.isEmpty) {
    title = rawText;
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
