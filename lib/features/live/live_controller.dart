import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as lk;

import '../../core/client.dart';
import '../../core/notifications.dart';
import '../../core/ui_sounds.dart';
import 'live_media.dart';
import 'live_models.dart';

enum LiveConnectionState { connecting, connected, reconnecting, failed, ended }

/// 管理单次云湖音视频通话：真实 LiveKit 房间连接、设备管理、屏幕共享、来源优先级互斥与 RTMP 混音。
class LiveCallController extends ChangeNotifier {
  LiveCallController({
    required this.client,
    required this.chatId,
    required this.chatType,
    required this.initialTitle,
    required this.selfId,
    required this.selfName,
    this.selfAvatar = '',
    this.initialRoomId = '',
    this.initialPreferredMicId = '',
    this.enableLiveKit = true,
  }) : _roomId = initialRoomId,
       _title = initialTitle {
    _participants = [
      LiveParticipant(
        id: selfId.isNotEmpty ? selfId : 'self',
        name: selfName.isNotEmpty ? selfName : '我',
        avatar: selfAvatar,
        muted: true,
        isSelf: true,
      ),
    ];
    _updateSub = client.updates.listen(_onCoreUpdate);
    if (enableLiveKit) {
      _deviceChangeSub = lk.Hardware.instance.onDeviceChange.stream.listen((_) {
        unawaited(refreshAudioDevices());
      });
    }
  }

  final CoreClient client;
  final String chatId;
  final int chatType;
  final String initialTitle;
  final String selfId, selfName, selfAvatar;
  final String initialRoomId;
  final String initialPreferredMicId;
  final bool enableLiveKit;

  StreamSubscription<Map<String, dynamic>>? _updateSub;
  StreamSubscription<List<lk.MediaDevice>>? _deviceChangeSub;
  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _roomListener;
  lk.LocalTrackPublication<lk.LocalVideoTrack>? _screenPub;
  lk.LocalTrackPublication<lk.LocalAudioTrack>? _screenAudioPub;
  lk.LocalVideoTrack? _screenVideoTrack;
  lk.LocalAudioTrack? _screenAudioTrack;
  lk.LocalTrackPublication<lk.LocalVideoTrack>? _rtmpVideoPub;
  lk.LocalTrackPublication<lk.LocalAudioTrack>? _rtmpAudioPub;
  lk.LocalVideoTrack? _rtmpVideoTrack;
  lk.LocalAudioTrack? _rtmpAudioTrack;
  bool _rtmpPublishing = false;
  bool _rtmpStarting = false;
  bool _rtmpPublishedVideo = false;
  bool _rtmpPublishedAudio = false;
  bool _recordingVideo = false;
  String _recordingPath = '';
  bool _pushingRecordVideo = false;
  bool _pushingRecordAudio = false;
  final BytesBuilder _recordAudioBuffer = BytesBuilder(copy: false);
  int _recordAudioSampleRate = 48000;
  int _recordAudioChannels = 2;

  Timer? _meterTimer;
  Timer? _durationTimer;
  Timer? _pttReleaseTimer;
  Timer? _rtmpPollTimer;
  Timer? _rtmpFrameTimer;
  Timer? _rtmpSyncDebounceTimer;
  Timer? _priorityNoticeTimer;
  bool _disposed = false;
  bool _appliedInitialMic = false;
  bool _fetchingRtmpFrame = false;

  String _roomId;
  String _title;
  String _roomOwnerId = '';
  String _joinToken = '';
  String _serverUrl = 'wss://livekit.jwznb.com';
  LiveConnectionState _state = LiveConnectionState.connecting;
  String? _error;
  String? _priorityNotice;
  String? _exitNoticeKey;
  bool _kickedDuplicate = false;
  String? _pinnedVideoParticipantId;
  Uint8List? _rtmpPreviewBytes;
  final Map<String, ({String name, String avatar})> _memberProfiles = {};
  final Set<String> _resolvingMemberIds = {};
  bool _groupMembersPreloaded = false;

  bool _muted = true;
  bool _cameraOn = false;
  bool _screenOn = false;
  bool _androidScreenAudioActive = false;
  bool _recording = false;
  bool _pttPressed = false;
  int _elapsedSeconds = 0;
  double _audioLevel = 0.0;

  LiveCallSettings _settings = const LiveCallSettings();
  RtmpServerStatus _rtmpStatus = const RtmpServerStatus();
  List<LiveParticipant> _participants = const [];
  List<LiveAudioDevice> _audioOutputs = const [];
  List<LiveAudioDevice> _audioInputs = const [];

  String get roomId => _roomId;
  String get title => _title;
  String get roomOwnerId => _roomOwnerId;
  /// 当前用户是否为该语音/视频房间房主（允许在挂断时选择关闭房间）。
  bool get isRoomOwner =>
      selfId.isNotEmpty && _roomOwnerId.isNotEmpty && _roomOwnerId == selfId;
  String get serverUrl => _serverUrl;
  LiveConnectionState get state => _state;
  String? get error => _error;
  String? get priorityNotice => _priorityNotice;
  String? get exitNoticeKey => _exitNoticeKey;
  bool get kickedDuplicate => _kickedDuplicate;
  String? get pinnedVideoParticipantId => _pinnedVideoParticipantId;
  Uint8List? get rtmpPreviewBytes => _rtmpPreviewBytes;
  bool get muted => _muted;
  bool get cameraOn => _cameraOn;
  bool get screenOn => _screenOn;
  bool get recording => _recording;
  bool get recordingVideo => _recordingVideo;
  String get recordingPath => _recordingPath;
  int get elapsedSeconds => _elapsedSeconds;
  double get audioLevel => _audioLevel;
  LiveCallSettings get settings => _settings;
  RtmpServerStatus get rtmpStatus => _rtmpStatus;
  RtmpRoomStatus? get currentRtmpRoom => _rtmpStatus.roomFor(chatId);
  List<LiveParticipant> get participants => _participants;
  List<LiveAudioDevice> get audioOutputs => _audioOutputs;
  List<LiveAudioDevice> get audioInputs => _audioInputs;
  lk.Room? get room => _room;

  /// 外部 RTMP 已启动且已有实际视频画面输入（最高优先级）。
  bool get rtmpHasVideoInput =>
      _rtmpStatus.running && (currentRtmpRoom?.hasVideoInput ?? false);

  /// 外部 RTMP 已启动且有声音输入（会与开启中的麦克风混音输出）。
  bool get rtmpHasAudioInput =>
      _rtmpStatus.running && (currentRtmpRoom?.hasAudioInput ?? false);

  /// 外部推流音频是否正与本机麦克风叠加混音。
  bool get rtmpAudioMixedWithMic => rtmpHasAudioInput && !_muted;

  /// 当前实际生效的摄像头视频流来源（外部推流 > 屏幕共享 > 摄像头）。
  LiveVideoSource get activeVideoSource {
    if (rtmpHasVideoInput) return LiveVideoSource.rtmp;
    if (_screenOn) return LiveVideoSource.screenShare;
    if (_cameraOn) return LiveVideoSource.camera;
    return LiveVideoSource.none;
  }

  /// 是否允许开启屏幕共享（外部推流有画面时禁止）。
  bool get canEnableScreenShare => !rtmpHasVideoInput;

  /// 是否允许开启摄像头（外部推流有画面或屏幕共享进行中时禁止）。
  bool get canEnableCamera => !rtmpHasVideoInput && !_screenOn;

  /// 兼容既有展示逻辑：RTMP 画面是否正作为摄像头出流。
  bool get rtmpCameraFeedActive => rtmpHasVideoInput;

  /// 外部推流已建立连接但尚未收到有效视频帧。
  bool get rtmpStreamReadyMuted =>
      _rtmpStatus.running &&
      (currentRtmpRoom?.publisherConnected ?? false) &&
      !rtmpHasVideoInput;

  /// 是否存在本地或远端活跃视频画面（用于桌面端自动展开宽屏双栏）。
  bool get hasAnyVideoStage =>
      rtmpHasVideoInput ||
      _screenOn ||
      _cameraOn ||
      rtmpStreamReadyMuted ||
      _participants.any((p) => p.videoTrack != null);

  /// 所有当前开启了视频画面（摄像头、屏幕共享或本地 RTMP 推流）的参与者。
  List<LiveParticipant> get videoParticipants => [
    for (final p in _participants)
      if (p.videoTrack != null || (p.isSelf && rtmpHasVideoInput)) p,
  ];

  /// 固定或取消固定某个视频参与者画面（对齐 Telegram 多人视频切换逻辑）。
  void togglePinVideo(String participantId) {
    if (_disposed) return;
    if (_pinnedVideoParticipantId == participantId) {
      _pinnedVideoParticipantId = null;
    } else {
      _pinnedVideoParticipantId = participantId;
    }
    notifyListeners();
  }

  /// 当前正在展示的主视频轨道（优先用户手动固定，其次远端视频，再次本地共享/摄像头）。
  LiveParticipant? get primaryVideoParticipant {
    final pinned = _pinnedVideoParticipantId;
    if (pinned != null && pinned.isNotEmpty) {
      for (final p in _participants) {
        if (p.id == pinned &&
            (p.videoTrack != null || (p.isSelf && rtmpHasVideoInput))) {
          return p;
        }
      }
    }
    for (final p in _participants) {
      if (!p.isSelf && p.videoTrack != null) return p;
    }
    for (final p in _participants) {
      if (p.videoTrack != null) return p;
    }
    return null;
  }

  Future<void> startOrJoin({
    List<String> inviteUserIds = const [],
    String? customTitle,
  }) async {
    if (_disposed) return;
    if (customTitle != null && customTitle.trim().isNotEmpty) {
      _title = customTitle.trim();
    }
    _state = LiveConnectionState.connecting;
    _error = null;
    _exitNoticeKey = null;
    notifyListeners();
    unawaited(TgUiSounds.instance.startCallConnecting());

    if (enableLiveKit) {
      if (Platform.isAndroid) {
        await NotificationService.instance.requestRuntimePermission('call');
      }
      await refreshAudioDevices();
    }

    try {
      final Map<String, dynamic> res;
      final creatingNew = _roomId.isEmpty;
      if (_roomId.isNotEmpty && inviteUserIds.isEmpty) {
        res = await client.request('joinLiveRoom', {
          'roomId': _roomId,
          'chatId': chatId,
        });
      } else {
        res = await client.request('createOrInviteLiveRoom', {
          'chatId': chatId,
          'chatType': chatType,
          'title': _title,
          'roomId': _roomId,
          'userIds': inviteUserIds,
        });
      }
      if (_disposed) return;
      final rid = (res['roomId'] as String?)?.trim() ?? '';
      if (rid.isNotEmpty) _roomId = rid;
      if (creatingNew && selfId.isNotEmpty) {
        _roomOwnerId = selfId;
      }
      _joinToken = (res['joinToken'] as String?)?.trim() ?? '';
      final url = (res['serverUrl'] as String?)?.trim() ?? '';
      if (url.isNotEmpty) _serverUrl = url;

      unawaited(_fetchRoomOwner());
      if (chatType == 2 && chatId.isNotEmpty) {
        unawaited(_preloadGroupMembers());
      }
      await _registerRtmpRoute();
      final connected = await _connectLiveKitRoom();

      if (_disposed || _state == LiveConnectionState.ended) return;
      if (connected) {
        _state = LiveConnectionState.connected;
        unawaited(TgUiSounds.instance.playCallJoined());
        _startTimers();
      } else {
        _state = LiveConnectionState.failed;
        unawaited(TgUiSounds.instance.playCallFailed());
      }
      _syncParticipantsFromRoom();
      notifyListeners();
    } on ClientError catch (e) {
      if (_disposed) return;
      unawaited(TgUiSounds.instance.playCallFailed());
      _error = e.message;
      _state = LiveConnectionState.failed;
      await _registerRtmpRoute();
      notifyListeners();
    } catch (e) {
      if (_disposed) return;
      unawaited(TgUiSounds.instance.playCallFailed());
      _error = e.toString();
      _state = LiveConnectionState.failed;
      await _registerRtmpRoute();
      notifyListeners();
    }
  }

  Future<bool> _connectLiveKitRoom() async {
    if (!enableLiveKit) return true;
    if (_joinToken.isEmpty || _serverUrl.isEmpty) {
      _error = 'missing live room token';
      return false;
    }
    try {
      await LiveMediaBridge.ensureHardwareAccelerationInitialized();
      final room = lk.Room(
        roomOptions: lk.RoomOptions(
          adaptiveStream: true,
          dynacast: true,
          stopLocalTrackOnUnpublish: true,
          defaultAudioCaptureOptions: LiveMediaBridge.buildAudioOptions(
            _settings,
          ),
          defaultAudioPublishOptions: const lk.AudioPublishOptions(
            dtx: true,
            red: true,
          ),
          defaultVideoPublishOptions: const lk.VideoPublishOptions(
            videoCodec: 'h264',
            simulcast: true,
            degradationPreference: lk.DegradationPreference.balanced,
            backupVideoCodec: lk.BackupVideoCodec(enabled: true, codec: 'vp8'),
          ),
        ),
      );
      _room = room;
      _roomListener = room.createListener()
        ..on<lk.RoomEvent>((_) {
          if (_disposed) return;
          _syncParticipantsFromRoom();
          notifyListeners();
        })
        ..on<lk.RoomReconnectingEvent>((_) {
          if (_disposed) return;
          _state = LiveConnectionState.reconnecting;
          unawaited(TgUiSounds.instance.startCallConnecting());
          notifyListeners();
        })
        ..on<lk.RoomReconnectedEvent>((_) {
          if (_disposed) return;
          _state = LiveConnectionState.connected;
          unawaited(TgUiSounds.instance.stopCallConnecting());
          _syncParticipantsFromRoom();
          notifyListeners();
        })
        ..on<lk.ParticipantConnectionQualityUpdatedEvent>((_) {
          if (_disposed) return;
          _syncParticipantsFromRoom();
          notifyListeners();
        })
        ..on<lk.RoomDisconnectedEvent>((event) {
          if (_disposed || _state == LiveConnectionState.ended) return;
          _handleRemoteDisconnect(event.reason);
        });

      await room.connect(
        _serverUrl,
        _joinToken,
        connectOptions: const lk.ConnectOptions(
          autoSubscribe: true,
          timeouts: lk.Timeouts(
            connection: Duration(seconds: 15),
            debounce: Duration(milliseconds: 20),
            publish: Duration(seconds: 15),
            subscribe: Duration(seconds: 15),
            peerConnection: Duration(seconds: 15),
            iceRestart: Duration(seconds: 15),
          ),
        ),
      );
      if (_disposed) {
        await room.disconnect();
        await room.dispose();
        return false;
      }
      _syncParticipantsFromRoom();
      if (rtmpHasVideoInput || rtmpHasAudioInput) {
        _scheduleRtmpLiveKitSync(immediate: true);
      }
      return true;
    } catch (e) {
      _error = e.toString();
      return false;
    }
  }


  Future<void> _fetchRoomOwner() async {
    if (_disposed || _roomId.isEmpty) return;
    try {
      final info = await client.request('getLiveRoomInfo', {'roomId': _roomId});
      if (_disposed) return;
      final room = info['room'];
      if (room is Map) {
        final owner = (room['userId'] ?? room['createBy'] ?? '').toString().trim();
        if (owner.isNotEmpty) {
          _roomOwnerId = owner;
        }
        final roomTitle = (room['title'] ?? '').toString().trim();
        if (roomTitle.isNotEmpty && _title.isEmpty) {
          _title = roomTitle;
        }
        notifyListeners();
      }
    } catch (_) {}
  }

  /// 处理服务端主动断开（例如同账号在另一客户端加入房间导致被踢出、房主关闭房间等）：
  /// 同账号异地加入时保留通话界面并弹出阻塞对话框供用户确认关闭或重新加入，绝不向服务端发送 hangUp/close 以免误踢新设备。
  void _handleRemoteDisconnect(lk.DisconnectReason? reason) {
    if (_disposed || _state == LiveConnectionState.ended) return;
    switch (reason) {
      case lk.DisconnectReason.duplicateIdentity:
        _exitNoticeKey = 'liveKickedDuplicate';
        _kickedDuplicate = true;
        _error = null;
        unawaited(TgUiSounds.instance.playCallLeft());
        unawaited(_cleanupResources());
        notifyListeners();
        return;
      case lk.DisconnectReason.roomDeleted:
        _exitNoticeKey = 'liveEndedByHost';
      case lk.DisconnectReason.participantRemoved:
        _exitNoticeKey = 'liveRemovedFromCall';
      case lk.DisconnectReason.clientInitiated:
        return;
      default:
        _state = LiveConnectionState.failed;
        unawaited(TgUiSounds.instance.playCallFailed());
        _syncParticipantsFromRoom();
        notifyListeners();
        return;
    }
    _state = LiveConnectionState.ended;
    unawaited(TgUiSounds.instance.playCallLeft());
    unawaited(_cleanupResources());
    notifyListeners();
  }

  /// 被同账号其他设备挤占下线后，用户选择关闭通话窗口。
  void dismissAfterKick() {
    if (_disposed) return;
    _kickedDuplicate = false;
    _state = LiveConnectionState.ended;
    notifyListeners();
  }

  /// 被同账号其他设备挤占下线后，用户选择重新加入当前视频聊天。
  Future<void> rejoinAfterKick() async {
    if (_disposed) return;
    _kickedDuplicate = false;
    _exitNoticeKey = null;
    _error = null;
    _state = LiveConnectionState.connecting;
    notifyListeners();
    await startOrJoin(customTitle: _title);
  }

  @visibleForTesting
  void handleRemoteDisconnectForTest(lk.DisconnectReason reason) =>
      _handleRemoteDisconnect(reason);

  @visibleForTesting
  void setConnectionStateForTest(LiveConnectionState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }


  static LiveSignalQuality _mapSignalQuality(lk.ConnectionQuality? q) =>
      switch (q) {
        lk.ConnectionQuality.excellent => LiveSignalQuality.excellent,
        lk.ConnectionQuality.good => LiveSignalQuality.good,
        lk.ConnectionQuality.poor ||
        lk.ConnectionQuality.lost => LiveSignalQuality.poor,
        _ => LiveSignalQuality.unknown,
      };

  void _syncParticipantsFromRoom() {
    final room = _room;
    if (room == null) {
      _updateSelfParticipant();
      return;
    }
    final list = <LiveParticipant>[];
    final local = room.localParticipant;
    final localVideo = _extractVideoTrack(local) ?? _rtmpVideoTrack ?? _screenVideoTrack;
    list.add(
      LiveParticipant(
        id: local?.identity.isNotEmpty == true
            ? local!.identity
            : (selfId.isNotEmpty ? selfId : 'self'),
        name: selfName.isNotEmpty ? selfName : (local?.name ?? '我'),
        avatar: selfAvatar,
        muted: _muted && !_pttPressed && !rtmpHasAudioInput,
        speaking:
            (local?.isSpeaking ?? false) ||
            _pttPressed ||
            (rtmpHasAudioInput && (currentRtmpRoom?.audioLevel ?? 0) > 0.05),
        cameraOn: _cameraOn || rtmpHasVideoInput,
        screenOn: _screenOn,
        isSelf: true,
        audioLevel: _audioLevel,
        signalQuality: _mapSignalQuality(local?.connectionQuality),
        connectionLost: local?.connectionQuality == lk.ConnectionQuality.lost,
        videoTrack: localVideo,
      ),
    );
    for (final remote in room.remoteParticipants.values) {
      final meta = _parseParticipantMeta(remote.metadata);
      final cached = _memberProfiles[remote.identity];
      final rawName = remote.name.trim();
      final usableRemoteName = rawName.isNotEmpty && rawName != remote.identity
          ? rawName
          : '';
      final name = cached != null && cached.name.isNotEmpty
          ? cached.name
          : (usableRemoteName.isNotEmpty
                ? usableRemoteName
                : (meta.nickname.isNotEmpty ? meta.nickname : remote.identity));
      final avatar = cached != null && cached.avatar.isNotEmpty
          ? cached.avatar
          : meta.avatar;
      if ((cached == null || cached.name.isEmpty || cached.avatar.isEmpty) &&
          remote.identity.isNotEmpty) {
        unawaited(_resolveParticipantProfile(remote.identity));
      }
      final vTrack = _extractVideoTrack(remote);
      final hasScreen = remote.videoTrackPublications.any(
        (p) => p.source == lk.TrackSource.screenShareVideo && !p.muted,
      );
      final hasCam = remote.videoTrackPublications.any(
        (p) => p.source == lk.TrackSource.camera && !p.muted,
      );
      list.add(
        LiveParticipant(
          id: remote.identity,
          name: name,
          avatar: avatar,
          muted: remote.isMuted,
          speaking: remote.isSpeaking,
          cameraOn: hasCam,
          screenOn: hasScreen,
          audioLevel: remote.audioLevel,
          signalQuality: _mapSignalQuality(remote.connectionQuality),
          connectionLost: remote.connectionQuality == lk.ConnectionQuality.lost,
          videoTrack: vTrack,
        ),
      );
    }
    _participants = list;
  }

  lk.VideoTrack? _extractVideoTrack(lk.Participant? p) {
    if (p == null) return null;
    for (final pub in p.videoTrackPublications) {
      if (pub.source == lk.TrackSource.screenShareVideo &&
          !pub.muted &&
          pub.track is lk.VideoTrack) {
        return pub.track as lk.VideoTrack;
      }
    }
    for (final pub in p.videoTrackPublications) {
      if (!pub.muted && pub.track is lk.VideoTrack) {
        return pub.track as lk.VideoTrack;
      }
    }
    return null;
  }

  ({String nickname, String avatar}) _parseParticipantMeta(String? raw) {
    if (raw == null || raw.trim().isEmpty) return (nickname: '', avatar: '');
    try {
      final map = jsonDecode(raw);
      if (map is Map) {
        return (
          nickname: (map['nickname'] ?? map['name'] ?? '').toString().trim(),
          avatar: (map['avatarUrl'] ?? map['avatar'] ?? '').toString().trim(),
        );
      }
    } catch (_) {}
    return (nickname: '', avatar: '');
  }

  /// 预加载群成员资料缓存，使房间成员列表与画面角标直接展示群内昵称与头像。
  Future<void> _preloadGroupMembers() async {
    if (_disposed || _groupMembersPreloaded || chatType != 2 || chatId.isEmpty) {
      return;
    }
    _groupMembersPreloaded = true;
    try {
      var page = 1;
      var changed = false;
      while (!_disposed && page <= 4) {
        final res = await client.request('getGroupMembers', {
          'chatId': chatId,
          'page': page,
          'query': '',
        });
        if (_disposed) return;
        final members = (res['members'] as List?) ?? const [];
        if (members.isEmpty) break;
        for (final row in members) {
          if (row is! Map) continue;
          final user = row['userInfo'];
          final map = user is Map ? user : row;
          final uid = (map['userId'] ?? map['id'] ?? '').toString().trim();
          if (uid.isEmpty) continue;
          final name = (map['nickname'] ?? map['name'] ?? '').toString().trim();
          final avatar = (map['avatarUrl'] ?? map['avatar'] ?? '').toString().trim();
          if (name.isNotEmpty || avatar.isNotEmpty) {
            _memberProfiles[uid] = (name: name, avatar: avatar);
            changed = true;
          }
        }
        if (res['hasMore'] != true) break;
        page++;
      }
      if (changed && !_disposed) {
        _syncParticipantsFromRoom();
        notifyListeners();
      }
    } catch (_) {}
  }

  /// 单个远端成员未命中群成员缓存时按 userId 补查昵称与头像，并立即刷新展示。
  Future<void> _resolveParticipantProfile(String userId) async {
    if (_disposed || userId.isEmpty || _resolvingMemberIds.contains(userId)) {
      return;
    }
    _resolvingMemberIds.add(userId);
    try {
      if (chatType == 2 && chatId.isNotEmpty) {
        try {
          final res = await client.request('getGroupMembers', {
            'chatId': chatId,
            'page': 1,
            'query': userId,
          });
          final members = (res['members'] as List?) ?? const [];
          for (final row in members) {
            if (row is! Map) continue;
            final user = row['userInfo'];
            final map = user is Map ? user : row;
            final uid = (map['userId'] ?? map['id'] ?? '').toString().trim();
            if (uid != userId) continue;
            final name = (map['nickname'] ?? map['name'] ?? '').toString().trim();
            final avatar = (map['avatarUrl'] ?? map['avatar'] ?? '').toString().trim();
            if (name.isNotEmpty || avatar.isNotEmpty) {
              _memberProfiles[uid] = (name: name, avatar: avatar);
              if (!_disposed) {
                _syncParticipantsFromRoom();
                notifyListeners();
              }
              return;
            }
          }
        } catch (_) {}
      }
      final res = await client.request('getChatUser', {'chatId': userId});
      if (_disposed) return;
      final user = res['user'];
      if (user is Map) {
        final name = (user['nickname'] ?? user['name'] ?? '').toString().trim();
        final avatar = (user['avatarUrl'] ?? user['avatar'] ?? '').toString().trim();
        if (name.isNotEmpty || avatar.isNotEmpty) {
          _memberProfiles[userId] = (name: name, avatar: avatar);
          _syncParticipantsFromRoom();
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  /// 供测试或外部预置参与者资料，验证房间成员昵称与头像解析逻辑。
  @visibleForTesting
  Future<void> resolveParticipantProfileForTest(String userId) =>
      _resolveParticipantProfile(userId);

  @visibleForTesting
  ({String name, String avatar})? cachedMemberProfileForTest(String userId) =>
      _memberProfiles[userId];

  void _startTimers() {
    _durationTimer?.cancel();
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed || _state == LiveConnectionState.ended) return;
      _elapsedSeconds++;
      notifyListeners();
    });
    _meterTimer?.cancel();
    _meterTimer = Timer.periodic(const Duration(milliseconds: 180), (_) {
      if (_disposed || _state == LiveConnectionState.ended) return;
      final localLevel = (!_muted || _pttPressed)
          ? (_room?.localParticipant?.audioLevel ?? 0.0).clamp(0.0, 1.0)
          : 0.0;
      final rtmpLevel = rtmpHasAudioInput
          ? (currentRtmpRoom?.audioLevel ?? 0.0).clamp(0.0, 1.0)
          : 0.0;
      final next = math.min(1.0, localLevel + rtmpLevel);
      if ((next - _audioLevel).abs() > 0.01) {
        _audioLevel = next;
        notifyListeners();
      }
    });
    _rtmpPollTimer?.cancel();
    _stopRtmpFramePolling();
    unawaited(TgUiSounds.instance.stopCallConnecting());
    _rtmpPollTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!_disposed && _rtmpStatus.running) {
        unawaited(refreshRtmpStatus());
      }
    });
  }

  void _onCoreUpdate(Map<String, dynamic> event) {
    if (_disposed) return;
    final type = event['@type'];
    if (type == 'updateRtmpStatus') {
      _applyRtmpStatus(RtmpServerStatus.fromJson(event));
      return;
    }
    if (type == 'updateLive') {
      final rid = (event['roomId'] as String?) ?? '';
      if (rid.isNotEmpty && rid == _roomId) {
        final t = (event['title'] as String?)?.trim() ?? '';
        if (t.isNotEmpty) {
          _title = t;
          notifyListeners();
        }
      }
    }
  }

  /// 应用最新 RTMP 状态并执行优先级仲裁：
  /// - 有视频流时自动开启并上报 RTMP 视频轨道（优先于本地摄像头和屏幕共享）；
  /// - 仅音频流时不开启也不上报视频流以节省资源，仅发布伴音轨道；
  /// - 仅视频流时保留麦克风开关与本地麦克风音频轨道，方便用户继续语音发言。
  void _applyRtmpStatus(RtmpServerStatus next) {
    _rtmpStatus = next;
    if (rtmpHasVideoInput) {
      var changed = false;
      if (_screenOn) {
        unawaited(stopScreenShare());
        changed = true;
      }
      if (_cameraOn) {
        unawaited(_disableCameraInternal(removePublication: true));
        changed = true;
      }
      if (changed) {
        _setPriorityNotice(null);
      }
      if (_rtmpVideoTrack == null) {
        _ensureRtmpFramePolling();
      } else {
        _stopRtmpFramePolling();
      }
    } else {
      if (_priorityNotice == 'livePriorityBlockedByRtmp') {
        _setPriorityNotice(null);
      }
      _stopRtmpFramePolling();
    }
    _scheduleRtmpLiveKitSync();
    _syncParticipantsFromRoom();
    notifyListeners();
  }

  void _scheduleRtmpLiveKitSync({bool immediate = false}) {
    if (!enableLiveKit ||
        (!Platform.isWindows &&
            !Platform.isAndroid &&
            !Platform.isIOS &&
            !Platform.isMacOS)) {
      return;
    }
    final wantVideo = rtmpHasVideoInput;
    final wantAudio = rtmpHasAudioInput;
    if (!wantVideo && !wantAudio) {
      _rtmpSyncDebounceTimer?.cancel();
      _rtmpSyncDebounceTimer = null;
      if (_rtmpPublishing || _rtmpStarting) {
        unawaited(_stopRtmpLiveKitPublish());
      }
      return;
    }
    if (_rtmpPublishing &&
        _rtmpPublishedVideo == wantVideo &&
        _rtmpPublishedAudio == wantAudio) {
      return;
    }
    if (immediate) {
      _rtmpSyncDebounceTimer?.cancel();
      _rtmpSyncDebounceTimer = null;
      unawaited(_syncRtmpLiveKitPublishNow());
      return;
    }
    if (_rtmpSyncDebounceTimer != null) return;
    // 短暂防抖（150ms），等待 OBS 音视频首包同时就绪后再启动一次桥接，避免先启后停。
    _rtmpSyncDebounceTimer = Timer(const Duration(milliseconds: 150), () {
      _rtmpSyncDebounceTimer = null;
      if (!_disposed) {
        unawaited(_syncRtmpLiveKitPublishNow());
      }
    });
  }

  Future<void> _syncRtmpLiveKitPublishNow() async {
    if (_disposed || _rtmpStarting) return;
    final wantVideo = rtmpHasVideoInput;
    final wantAudio = rtmpHasAudioInput;
    if (!wantVideo && !wantAudio) {
      await _stopRtmpLiveKitPublish();
      return;
    }
    if (_rtmpPublishing) {
      if (_rtmpPublishedVideo == wantVideo && _rtmpPublishedAudio == wantAudio) {
        return;
      }
      await _stopRtmpLiveKitPublish();
    }
    if (_disposed) return;
    await _startRtmpLiveKitPublish(
      wantVideo: rtmpHasVideoInput,
      wantAudio: rtmpHasAudioInput,
    );
  }

  /// 外部测试或模拟状态注入 RTMP 状态（用于验证优先级规则）。
  @visibleForTesting
  void applyRtmpStatusForTest(RtmpServerStatus next) => _applyRtmpStatus(next);

  void _setPriorityNotice(
    String? key, {
    Duration autoDismiss = const Duration(milliseconds: 3500),
  }) {
    _priorityNoticeTimer?.cancel();
    _priorityNoticeTimer = null;
    _priorityNotice = key;
    if (key != null && !_disposed) {
      _priorityNoticeTimer = Timer(autoDismiss, () {
        if (_disposed || _priorityNotice != key) return;
        _priorityNotice = null;
        notifyListeners();
      });
    }
  }

  void clearPriorityNotice() {
    if (_priorityNotice == null) return;
    _setPriorityNotice(null);
    notifyListeners();
  }

  Future<void> refreshAudioDevices() async {
    if (_disposed || !enableLiveKit) return;
    final outputs = await LiveMediaBridge.listAudioOutputs();
    final inputs = await LiveMediaBridge.listAudioInputs();
    if (_disposed) return;
    _audioOutputs = outputs;
    _audioInputs = inputs;
    if (!_appliedInitialMic && initialPreferredMicId.isNotEmpty && inputs.isNotEmpty) {
      _appliedInitialMic = true;
      LiveAudioDevice? matched;
      final prefLower = initialPreferredMicId.toLowerCase();
      for (final d in inputs) {
        if (d.id == initialPreferredMicId ||
            d.label.toLowerCase() == prefLower ||
            d.label.toLowerCase().contains(prefLower) ||
            prefLower.contains(d.label.toLowerCase())) {
          matched = d;
          break;
        }
      }
      if (matched != null) {
        _settings = _settings.copyWith(
          microphoneId: matched.id,
          microphone: matched.label,
        );
      }
    }
    notifyListeners();
  }

  Future<void> selectSpeaker(LiveAudioDevice? device) async {
    if (_disposed) return;
    _settings = _settings.copyWith(
      speakerId: device?.id ?? '',
      speaker: device?.label ?? '',
    );
    if (enableLiveKit) {
      await LiveMediaBridge.selectAudioOutput(device, room: _room);
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> toggleSpeakerphone() async {
    if (_disposed) return;
    final next = !_settings.speakerphoneOn;
    _settings = _settings.copyWith(speakerphoneOn: next);
    if (enableLiveKit) {
      await LiveMediaBridge.setSpeakerphone(next);
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> selectMicrophone(LiveAudioDevice? device) async {
    if (_disposed) return;
    _settings = _settings.copyWith(
      microphoneId: device?.id ?? '',
      microphone: device?.label ?? '',
    );
    if (enableLiveKit) {
      await LiveMediaBridge.selectAudioInput(
        device,
        room: _room,
        local: _room?.localParticipant,
        settings: _settings,
      );
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> setNoiseSuppression(bool enabled) async {
    if (_disposed) return;
    _settings = _settings.copyWith(noiseSuppression: enabled);
    if (enableLiveKit) {
      await LiveMediaBridge.applyNoiseSuppression(
        enabled,
        local: _room?.localParticipant,
        settings: _settings,
      );
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> toggleMute() async {
    if (_disposed) return;
    await _setMuted(!_muted);
  }

  Future<void> _setMuted(bool nextMuted) async {
    if (!nextMuted && enableLiveKit && Platform.isAndroid) {
      final granted = await NotificationService.instance
          .requestRuntimePermission('microphone');
      if (!granted) {
        _muted = true;
        _error = '请在系统设置中允许使用麦克风。';
        if (!_disposed) notifyListeners();
        return;
      }
    }
    _muted = nextMuted;
    if (enableLiveKit && _room?.localParticipant != null) {
      try {
        if (Platform.isAndroid && _screenOn && _androidScreenAudioActive) {
          await LiveMediaBridge.setAndroidScreenAudioSuppressMic(nextMuted);
          await _room!.localParticipant!.setMicrophoneEnabled(
            true,
            audioCaptureOptions: LiveMediaBridge.buildAudioOptions(_settings),
          );
        } else if ((Platform.isAndroid || Platform.isIOS) &&
            _rtmpPublishing &&
            _rtmpPublishedAudio) {
          await LiveMediaBridge.setRtmpSuppressMic(nextMuted);
          await _room!.localParticipant!.setMicrophoneEnabled(
            true,
            audioCaptureOptions: LiveMediaBridge.buildAudioOptions(_settings),
          );
        } else {
          await _room!.localParticipant!.setMicrophoneEnabled(
            !nextMuted,
            audioCaptureOptions: LiveMediaBridge.buildAudioOptions(_settings),
          );
        }
      } catch (e) {
        _error = e.toString();
      }
    }
    if (_disposed) return;
    _syncParticipantsFromRoom();
    notifyListeners();
  }

  void handleKeyEvent(KeyEvent event) {
    if (_disposed || !_settings.pushToTalk) return;
    if (event.logicalKey != _settings.shortcutKey) return;
    if (event is KeyDownEvent) {
      _pttReleaseTimer?.cancel();
      if (!_pttPressed) {
        _pttPressed = true;
        if (_muted) unawaited(_setMuted(false));
        notifyListeners();
      }
    } else if (event is KeyUpEvent && _pttPressed) {
      _pttReleaseTimer?.cancel();
      final delay = Duration(milliseconds: _settings.releaseDelayMs);
      void release() {
        if (_disposed) return;
        _pttPressed = false;
        unawaited(_setMuted(true));
        notifyListeners();
      }

      if (delay == Duration.zero) {
        release();
      } else {
        _pttReleaseTimer = Timer(delay, release);
      }
    }
  }

  /// 开关摄像头：受优先级约束（外部推流有画面或屏幕共享进行中时禁止开启）。
  Future<bool> toggleCamera() async {
    if (_disposed) return false;
    if (!_cameraOn) {
      if (rtmpHasVideoInput) {
        _setPriorityNotice('livePriorityBlockedByRtmp');
        notifyListeners();
        return false;
      }
      if (_screenOn) {
        _setPriorityNotice('livePriorityBlockedByScreen');
        notifyListeners();
        return false;
      }
      if (enableLiveKit && Platform.isAndroid) {
        final granted = await NotificationService.instance
            .requestRuntimePermission('camera');
        if (!granted) {
          _error = '请在系统设置中允许使用相机。';
          if (!_disposed) notifyListeners();
          return false;
        }
      }
      _cameraOn = true;
      _setPriorityNotice(null);
      if (enableLiveKit && _room?.localParticipant != null) {
        try {
          await _room!.localParticipant!.setCameraEnabled(true);
        } catch (e) {
          _cameraOn = false;
          _error = e.toString();
        }
      }
    } else {
      await _disableCameraInternal();
    }
    if (_disposed) return false;
    _syncParticipantsFromRoom();
    notifyListeners();
    return _cameraOn;
  }

  Future<void> _disableCameraInternal({bool removePublication = false}) async {
    final wasOn = _cameraOn;
    _cameraOn = false;
    final local = _room?.localParticipant;
    if (!enableLiveKit || local == null) return;
    if (removePublication) {
      for (final pub in local.videoTrackPublications.toList()) {
        if (pub.source == lk.TrackSource.camera &&
            pub.sid != _rtmpVideoPub?.sid) {
          try {
            await local.removePublishedTrack(pub.sid);
          } catch (_) {}
        }
      }
      return;
    }
    if (!wasOn) return;
    try {
      await local.setCameraEnabled(false);
    } catch (_) {}
  }

  /// 开启真实屏幕共享（视作摄像头视频轨道发出）；受外部推流优先级限制，并自动关闭摄像头。
  Future<bool> startScreenShare({
    String? sourceId,
    bool captureSystemAudio = false,
  }) async {
    if (_disposed) return false;
    if (rtmpHasVideoInput) {
      _setPriorityNotice('livePriorityBlockedByRtmp');
      notifyListeners();
      return false;
    }
    if (_cameraOn) {
      await _disableCameraInternal();
    }
    if (_screenOn) {
      await stopScreenShare();
    }
    if (enableLiveKit) {
      try {
        final tracks = await LiveMediaBridge.createScreenAsCameraTrack(
          sourceId: sourceId,
          captureSystemAudio: captureSystemAudio,
        );
        if (_disposed || rtmpHasVideoInput) {
          await tracks.video.stop();
          await tracks.audio?.stop();
          await LiveMediaBridge.stopAndroidScreenShareService();
          return false;
        }
        _screenVideoTrack = tracks.video;
        _screenAudioTrack = tracks.audio;
        tracks.video.mediaStreamTrack.onEnded = () {
          if (!_disposed && _screenOn) {
            unawaited(stopScreenShare());
          }
        };
        if (Platform.isAndroid) {
          unawaited(
            LiveMediaBridge.watchAndroidScreenShareStop(() {
              if (!_disposed && _screenOn) {
                unawaited(stopScreenShare());
              }
            }),
          );
        }
        final local = _room?.localParticipant;
        if (local != null) {
          _screenPub = await local.publishVideoTrack(tracks.video);
          if (tracks.audio != null) {
            _screenAudioPub = await local.publishAudioTrack(tracks.audio!);
          }
          if (Platform.isAndroid && captureSystemAudio) {
            final micGranted = await NotificationService.instance
                .requestRuntimePermission('microphone');
            if (micGranted) {
              final started =
                  await LiveMediaBridge.startAndroidScreenSystemAudio(
                suppressMic: _muted,
              );
              _androidScreenAudioActive = started;
              if (started && _muted) {
                await local.setMicrophoneEnabled(
                  true,
                  audioCaptureOptions: LiveMediaBridge.buildAudioOptions(
                    _settings,
                  ),
                );
              }
            }
          }
        }
      } catch (e) {
        _error = e.toString();
        notifyListeners();
        return false;
      }
    }
    _screenOn = true;
    _priorityNotice = null;
    _syncParticipantsFromRoom();
    notifyListeners();
    return true;
  }

  Future<void> stopScreenShare() async {
    if (!_screenOn && _screenVideoTrack == null) return;
    _screenOn = false;
    final local = _room?.localParticipant;
    final vPub = _screenPub;
    final aPub = _screenAudioPub;
    _screenPub = null;
    _screenAudioPub = null;
    if (local != null && vPub != null) {
      try {
        await local.removePublishedTrack(vPub.sid);
      } catch (_) {}
    }
    if (local != null && aPub != null) {
      try {
        await local.removePublishedTrack(aPub.sid);
      } catch (_) {}
    }
    try {
      await _screenVideoTrack?.stop();
    } catch (_) {}
    try {
      await _screenAudioTrack?.stop();
    } catch (_) {}
    _screenVideoTrack = null;
    _screenAudioTrack = null;
    final hadAndroidAudio = _androidScreenAudioActive;
    _androidScreenAudioActive = false;
    await LiveMediaBridge.watchAndroidScreenShareStop(null);
    await LiveMediaBridge.stopAndroidScreenShareService();
    if (hadAndroidAudio && _muted && local != null) {
      try {
        await local.setMicrophoneEnabled(
          false,
          audioCaptureOptions: LiveMediaBridge.buildAudioOptions(_settings),
        );
      } catch (_) {}
    }
    if (_priorityNotice == 'livePriorityBlockedByScreen') {
      _setPriorityNotice(null);
    }
    if (!_disposed) {
      _syncParticipantsFromRoom();
      notifyListeners();
    }
  }

  Future<void> editTitle(String next) async {
    final trimmed = next.trim();
    if (trimmed.isEmpty || _disposed) return;
    _title = trimmed;
    notifyListeners();
    if (_roomId.isEmpty) return;
    try {
      await client.request('editLiveRoomTitle', {
        'roomId': _roomId,
        'title': trimmed,
      });
    } catch (_) {}
  }

  Future<void> inviteMore(List<String> userIds) async {
    if (userIds.isEmpty || _disposed) return;
    try {
      await client.request('createOrInviteLiveRoom', {
        'chatId': chatId,
        'chatType': chatType,
        'title': _title,
        'roomId': _roomId,
        'userIds': userIds,
      });
    } catch (_) {}
  }

  void toggleRecording() {
    if (_disposed) return;
    if (_recording) {
      unawaited(stopRecording());
      return;
    }
    _recording = true;
    unawaited(TgUiSounds.instance.playRecordStart());
    notifyListeners();
  }

  /// 开始真实本地通话录音／录屏，写入用户指定的本地 WAV 或 MP4 文件。
  Future<bool> startRecording({
    required String path,
    required String title,
    required bool recordVideo,
    required bool landscape,
    int fps = 12,
  }) async {
    if (_disposed || _recording) return false;
    try {
      await client.request('callRecordStart', {
        'path': path,
        'title': title,
        'recordVideo': recordVideo,
        'landscape': landscape,
        'fps': fps,
      });
      _recording = true;
      _recordingVideo = recordVideo;
      _recordingPath = path;
      unawaited(TgUiSounds.instance.playRecordStart());
      await LiveMediaBridge.startCallRecordingLoopback((pcm, sr, ch) {
        unawaited(pushRecordAudio(pcm, sampleRate: sr, channels: ch));
      });
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  /// 喂入一段 16 位交错 PCM 音频数据到本地通话录音器（使用连续缓冲队列，避免繁忙时丢音）。
  Future<void> pushRecordAudio(
    Uint8List pcmBytes, {
    int sampleRate = 48000,
    int channels = 2,
  }) async {
    if (_disposed || !_recording || pcmBytes.isEmpty) {
      return;
    }
    _recordAudioSampleRate = sampleRate;
    _recordAudioChannels = channels;
    _recordAudioBuffer.add(pcmBytes);
    await _drainRecordAudioBuffer();
  }

  Future<void> _drainRecordAudioBuffer({bool force = false}) async {
    if (_pushingRecordAudio) return;
    _pushingRecordAudio = true;
    try {
      while (_recordAudioBuffer.isNotEmpty && (force || (_recording && !_disposed))) {
        final chunk = _recordAudioBuffer.takeBytes();
        if (chunk.isEmpty) break;
        await client.request('callRecordPushAudio', {
          'pcmBase64': base64Encode(chunk),
          'sampleRate': _recordAudioSampleRate,
          'channels': _recordAudioChannels,
        });
      }
    } catch (_) {
    } finally {
      _pushingRecordAudio = false;
    }
  }

  /// 喂入一帧 RGBA 通话画面到本地 MP4 编码器。
  Future<void> pushRecordVideoFrame(
    Uint8List rgbaBytes,
    int width,
    int height,
  ) async {
    if (_disposed ||
        !_recording ||
        !_recordingVideo ||
        rgbaBytes.isEmpty ||
        width <= 0 ||
        height <= 0 ||
        _pushingRecordVideo) {
      return;
    }
    _pushingRecordVideo = true;
    try {
      await client.request('callRecordPushVideoFrame', {
        'rgbaBase64': base64Encode(rgbaBytes),
        'width': width,
        'height': height,
      });
    } catch (_) {
    } finally {
      _pushingRecordVideo = false;
    }
  }

  /// 停止本地通话录音并完成文件封包，返回保存路径。
  Future<String?> stopRecording() async {
    if (!_recording) return null;
    final savedPath = _recordingPath;
    _recording = false;
    _recordingVideo = false;
    _recordingPath = '';
    await LiveMediaBridge.stopCallRecordingLoopback();
    // 等待已采集的尾段音频与在途帧写入完成后再封包索引头，确保文件完整。
    final deadline = DateTime.now().add(const Duration(milliseconds: 600));
    while ((_pushingRecordAudio || _pushingRecordVideo) &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
    await _drainRecordAudioBuffer(force: true);
    try {
      final res = await client.request('callRecordStop', const {});
      final p = (res['path'] as String?)?.trim() ?? '';
      if (!_disposed) notifyListeners();
      return p.isNotEmpty ? p : savedPath;
    } catch (_) {
      if (!_disposed) notifyListeners();
      return savedPath.isNotEmpty ? savedPath : null;
    }
  }

  /// 将本地 RTMP 解码流发布到 LiveKit 房间：
  /// - 含视频流时自动清除旧的静默摄像头轨道并以原画分辨率 + 保持清晰度策略发布新视频轨道；
  /// - 仅音频流时以纯音频模式启动桥接进程，不创建也不上报视频流以节省资源；
  /// - 仅视频流时不发布 RTMP 伴音轨道，保留用户本地麦克风开关与音频流。
  Future<void> _startRtmpLiveKitPublish({
    required bool wantVideo,
    required bool wantAudio,
  }) async {
    if (_disposed ||
        !enableLiveKit ||
        (!Platform.isWindows && !Platform.isAndroid && !Platform.isIOS && !Platform.isMacOS) ||
        _rtmpStarting ||
        _rtmpPublishing ||
        (!wantVideo && !wantAudio)) {
      return;
    }
    final local = _room?.localParticipant;
    final bridgePort = _rtmpStatus.bridgePort;
    if (local == null || bridgePort <= 0) return;
    _rtmpStarting = true;
    try {
      if (wantVideo) {
        if (_screenOn) {
          await stopScreenShare();
        }
        // 顺序移除旧的摄像头轨道（包含之前关闭摄像头残留的静音发布），避免远端只读到旧的静音轨道而看不到画面。
        await _disableCameraInternal(removePublication: true);
      }
      if (!Platform.isWindows) {
        await _startMobileOrAppleRtmpPublish(
          bridgePort: bridgePort,
          wantVideo: wantVideo,
          wantAudio: wantAudio,
        );
        return;
      }
      final hwnd = await LiveMediaBridge.startRtmpBridge(
        port: bridgePort,
        chatId: chatId,
        audioOnly: !wantVideo,
        silentLocal: _rtmpStatus.localAudioMute,
      );
      if (_disposed ||
          (!rtmpHasVideoInput && !rtmpHasAudioInput) ||
          hwnd.isEmpty) {
        await LiveMediaBridge.stopRtmpBridge();
        return;
      }
      // 轮询等待离屏 Win32 窗口出现在系统窗口采集列表中，避免窗口刚创建即查询失败。
      for (var attempt = 0; attempt < 8; attempt++) {
        await Future<void>.delayed(
          Duration(milliseconds: attempt == 0 ? 120 : 100),
        );
        if (_disposed || (!rtmpHasVideoInput && !rtmpHasAudioInput)) {
          await LiveMediaBridge.stopRtmpBridge();
          return;
        }
        try {
          final sources = await rtc.desktopCapturer.getSources(
            types: const [rtc.SourceType.Window],
            thumbnailSize: rtc.ThumbnailSize(160, 90),
          );
          if (sources.any((s) => s.id == hwnd)) break;
        } catch (_) {}
      }

      final liveLocal = _room?.localParticipant;
      if (_disposed || liveLocal == null) {
        await LiveMediaBridge.stopRtmpBridge();
        return;
      }

      if (!wantVideo) {
        final audioTrack = await LiveMediaBridge.createRtmpAudioOnlyTrack(
          sourceId: hwnd,
        );
        if (_disposed ||
            audioTrack == null ||
            !rtmpHasAudioInput ||
            _room?.localParticipant == null) {
          await audioTrack?.stop();
          await LiveMediaBridge.stopRtmpBridge();
          return;
        }
        _rtmpAudioTrack = audioTrack;
        _rtmpAudioPub = await _room!.localParticipant!.publishAudioTrack(
          audioTrack,
        );
        _rtmpPublishing = true;
        _rtmpPublishedVideo = false;
        _rtmpPublishedAudio = true;
        _syncParticipantsFromRoom();
        if (!_disposed) notifyListeners();
        return;
      }

      final roomInfo = currentRtmpRoom;
      final srcW = (roomInfo?.width ?? 0) >= 16 ? roomInfo!.width : null;
      final srcH = (roomInfo?.height ?? 0) >= 16 ? roomInfo!.height : null;
      final configuredKbps = _rtmpStatus.bitrateKbps.clamp(500, 20000);
      final targetFps = (roomInfo != null && roomInfo.fps >= 15)
          ? roomInfo.fps.round().clamp(15, 60)
          : 30;

      final tracks = await LiveMediaBridge.createScreenAsCameraTrack(
        sourceId: hwnd,
        captureSystemAudio: wantAudio,
        skipAudioTargetResolve: true,
        width: srcW,
        height: srcH,
        bitrateKbps: configuredKbps,
        maxFrameRate: targetFps,
      );
      if (_disposed || !rtmpHasVideoInput || _room?.localParticipant == null) {
        await tracks.video.stop();
        await tracks.audio?.stop();
        await LiveMediaBridge.stopRtmpBridge();
        return;
      }
      tracks.video.mediaStreamTrack.enabled = true;
      _rtmpVideoTrack = tracks.video;
      _rtmpAudioTrack = tracks.audio;
      final publishOptions = lk.VideoPublishOptions(
        simulcast: false,
        degradationPreference: lk.DegradationPreference.maintainResolution,
        videoEncoding: lk.VideoEncoding(
          maxBitrate: configuredKbps * 1000,
          maxFramerate: targetFps,
        ),
      );
      _rtmpVideoPub = await _room!.localParticipant!.publishVideoTrack(
        tracks.video,
        publishOptions: publishOptions,
      );
      if (_rtmpVideoPub?.muted == true) {
        await _rtmpVideoPub!.unmute();
      }
      if (tracks.audio != null) {
        _rtmpAudioPub = await _room!.localParticipant!.publishAudioTrack(
          tracks.audio!,
        );
      }
      _rtmpPublishing = true;
      _rtmpPublishedVideo = true;
      _rtmpPublishedAudio = tracks.audio != null;
      // 原生视频轨道已就绪，停止 JPEG 预览轮询以减少 CPU 与延迟。
      _stopRtmpFramePolling();
      _syncParticipantsFromRoom();
      if (!_disposed) notifyListeners();
    } catch (_) {
      await _stopRtmpLiveKitPublish();
    } finally {
      _rtmpStarting = false;
    }
  }


  /// Android / iOS / macOS 端 RTMP 原生硬件解码与 WebRTC 直通注入发布。
  Future<void> _startMobileOrAppleRtmpPublish({
    required int bridgePort,
    required bool wantVideo,
    required bool wantAudio,
  }) async {
    final local = _room?.localParticipant;
    if (_disposed || local == null) return;
    final roomInfo = currentRtmpRoom;
    final configuredKbps = _rtmpStatus.bitrateKbps.clamp(500, 20000);
    final targetFps = (roomInfo != null && roomInfo.fps >= 15)
        ? roomInfo.fps.round().clamp(15, 60)
        : 30;
    String videoTrackId = '';
    if (wantVideo) {
      final track = await lk.LocalVideoTrack.createCameraTrack(
        const lk.CameraCaptureOptions(
          cameraPosition: lk.CameraPosition.front,
        ),
      );
      if (_disposed || !rtmpHasVideoInput || _room?.localParticipant == null) {
        await track.stop();
        return;
      }
      _rtmpVideoTrack = track;
      videoTrackId = track.mediaStreamTrack.id ?? '';
      final publishOptions = lk.VideoPublishOptions(
        videoCodec: 'h264',
        simulcast: false,
        degradationPreference: lk.DegradationPreference.maintainResolution,
        videoEncoding: lk.VideoEncoding(
          maxBitrate: configuredKbps * 1000,
          maxFramerate: targetFps,
        ),
      );
      _rtmpVideoPub = await _room!.localParticipant!.publishVideoTrack(
        track,
        publishOptions: publishOptions,
      );
      if (_rtmpVideoPub?.muted == true) {
        await _rtmpVideoPub!.unmute();
      }
    }
    if (wantAudio) {
      try {
        await _room!.localParticipant!.setMicrophoneEnabled(
          true,
          audioCaptureOptions: LiveMediaBridge.buildAudioOptions(_settings),
        );
      } catch (_) {}
    }
    final token = await LiveMediaBridge.startRtmpBridge(
      port: bridgePort,
      chatId: chatId,
      audioOnly: !wantVideo,
      silentLocal: _rtmpStatus.localAudioMute,
      videoTrackId: videoTrackId,
      suppressMic: _muted,
    );
    if (token.isEmpty || _disposed) {
      await _stopRtmpLiveKitPublish();
      return;
    }
    _rtmpPublishing = true;
    _rtmpPublishedVideo = wantVideo;
    _rtmpPublishedAudio = wantAudio;
    _stopRtmpFramePolling();
    _syncParticipantsFromRoom();
    if (!_disposed) notifyListeners();
  }

  Future<void> _stopRtmpLiveKitPublish() async {
    final hadActive =
        _rtmpPublishing ||
        _rtmpStarting ||
        _rtmpVideoPub != null ||
        _rtmpAudioPub != null ||
        _rtmpVideoTrack != null ||
        _rtmpAudioTrack != null;
    _rtmpPublishing = false;
    _rtmpPublishedVideo = false;
    _rtmpPublishedAudio = false;
    if (!hadActive) return;
    final local = _room?.localParticipant;
    final vPub = _rtmpVideoPub;
    final aPub = _rtmpAudioPub;
    _rtmpVideoPub = null;
    _rtmpAudioPub = null;
    if (local != null && vPub != null) {
      try {
        await local.removePublishedTrack(vPub.sid);
      } catch (_) {}
    }
    if (local != null && aPub != null) {
      try {
        await local.removePublishedTrack(aPub.sid);
      } catch (_) {}
    }
    try {
      await _rtmpVideoTrack?.stop();
    } catch (_) {}
    try {
      await _rtmpAudioTrack?.stop();
    } catch (_) {}
    _rtmpVideoTrack = null;
    _rtmpAudioTrack = null;
    await LiveMediaBridge.stopRtmpBridge();
  }

  void updateSettings(LiveCallSettings next) {
    if (_disposed) return;
    final nsChanged = next.noiseSuppression != _settings.noiseSuppression;
    _settings = next;
    if (nsChanged && enableLiveKit) {
      unawaited(
        LiveMediaBridge.applyNoiseSuppression(
          next.noiseSuppression,
          local: _room?.localParticipant,
          settings: _settings,
        ),
      );
    }
    notifyListeners();
  }

  Future<void> _registerRtmpRoute() async {
    try {
      final res = await client.request('rtmpRegisterRoom', {
        'chatId': chatId,
        'roomId': _roomId,
      });
      if (!_disposed && res.isNotEmpty) {
        _applyRtmpStatus(RtmpServerStatus.fromJson(res));
      }
    } catch (_) {}
  }


  void _ensureRtmpFramePolling() {
    if (_rtmpFrameTimer != null || _disposed) return;
    _rtmpFrameTimer = Timer.periodic(const Duration(milliseconds: 90), (_) {
      if (_disposed || !rtmpHasVideoInput) {
        _stopRtmpFramePolling();
        return;
      }
      if (_fetchingRtmpFrame) return;
      unawaited(_pollRtmpPreviewFrame());
    });
  }

  void _stopRtmpFramePolling() {
    _rtmpFrameTimer?.cancel();
    _rtmpFrameTimer = null;
    if (_rtmpPreviewBytes != null) {
      _rtmpPreviewBytes = null;
    }
  }

  Future<void> _pollRtmpPreviewFrame() async {
    _fetchingRtmpFrame = true;
    try {
      final res = await client.request('rtmpReadLatestFrame', {'chatId': chatId});
      if (_disposed) return;
      final b64 = (res['previewJpegBase64'] as String?) ?? '';
      if (b64.isNotEmpty) {
        _rtmpPreviewBytes = base64Decode(b64);
        notifyListeners();
      }
    } catch (_) {
    } finally {
      _fetchingRtmpFrame = false;
    }
  }

  Future<void> refreshRtmpStatus() async {
    if (_disposed) return;
    try {
      final res = await client.request('rtmpGetStatus', {'chatId': chatId});
      if (!_disposed && res.isNotEmpty) {
        _applyRtmpStatus(RtmpServerStatus.fromJson(res));
      }
    } catch (_) {}
  }

  Future<String?> toggleRtmpServer() async {
    if (_disposed) return null;
    try {
      final res = await client.request(
        _rtmpStatus.running ? 'rtmpStopServer' : 'rtmpStartServer',
        const {},
      );
      if (!_disposed && res.isNotEmpty) {
        _applyRtmpStatus(RtmpServerStatus.fromJson(res));
      }
      return null;
    } on ClientError catch (e) {
      return e.message;
    }
  }

  Future<String?> configureRtmp({
    String? bindIp,
    int? port,
    int? bitrateKbps,
    String? streamKey,
    bool regenerateKey = false,
    String? hwaccel,
    int? decodeThreads,
    bool? lowLatency,
    int? bufferMs,
    int? maxFps,
    String? scalePreset,
    bool? localAudioMute,
  }) async {
    if (_disposed) return null;
    try {
      final res = await client.request('rtmpConfigure', {
        'chatId': chatId,
        'bindIp': ?bindIp,
        'port': ?port,
        'bitrateKbps': ?bitrateKbps,
        'streamKey': ?streamKey,
        'regenerateKey': regenerateKey,
        'hwaccel': ?hwaccel,
        'decodeThreads': ?decodeThreads,
        'lowLatency': ?lowLatency,
        'bufferMs': ?bufferMs,
        'maxFps': ?maxFps,
        'scalePreset': ?scalePreset,
        'localAudioMute': ?localAudioMute,
      });
      if (!_disposed && res.isNotEmpty) {
        _applyRtmpStatus(RtmpServerStatus.fromJson(res));
      }
      return null;
    } on ClientError catch (e) {
      return e.message;
    }
  }

  /// 查询当前内置媒体引擎与原生硬件解码能力。
  Future<Map<String, dynamic>> getMediaCapabilities() async {
    if (_disposed) return const {};
    try {
      return await client.request('getMediaCapabilities', const {});
    } catch (_) {
      return const {};
    }
  }

  void _updateSelfParticipant() {
    if (_participants.isEmpty) return;
    final self = _participants.first;
    _participants = [
      self.copyWith(
        muted: _muted && !_pttPressed && !rtmpHasAudioInput,
        speaking: _pttPressed || (!_muted && _audioLevel > 0.05),
        cameraOn: _cameraOn || rtmpHasVideoInput,
        screenOn: _screenOn,
        audioLevel: _audioLevel,
        videoTrack: _screenVideoTrack,
        clearVideoTrack: _screenVideoTrack == null,
      ),
      ..._participants.skip(1),
    ];
  }

  Future<void> hangUp() async {
    if (_state == LiveConnectionState.ended) return;
    _state = LiveConnectionState.ended;
    unawaited(TgUiSounds.instance.playCallLeft());
    await _cleanupResources();
    if (_roomId.isNotEmpty) {
      try {
        await client.request('hangUpLiveRoom', {'roomId': _roomId});
      } catch (_) {}
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> endCallForAll() async {
    if (_state == LiveConnectionState.ended) return;
    _state = LiveConnectionState.ended;
    unawaited(TgUiSounds.instance.playCallLeft());
    await _cleanupResources();
    if (_roomId.isNotEmpty) {
      try {
        await client.request('closeLiveRoom', {'roomId': _roomId});
      } catch (_) {}
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> _cleanupResources() async {
    _meterTimer?.cancel();
    _durationTimer?.cancel();
    _pttReleaseTimer?.cancel();
    _rtmpPollTimer?.cancel();
    _rtmpFrameTimer?.cancel();
    _rtmpFrameTimer = null;
    _rtmpSyncDebounceTimer?.cancel();
    _rtmpSyncDebounceTimer = null;
    _priorityNoticeTimer?.cancel();
    _priorityNoticeTimer = null;
    if (_recording) {
      await stopRecording();
    }
    await _stopRtmpLiveKitPublish();
    await stopScreenShare();
    await _roomListener?.dispose();
    _roomListener = null;
    final room = _room;
    _room = null;
    if (room != null) {
      try {
        await room.disconnect();
      } catch (_) {}
      try {
        await room.dispose();
      } catch (_) {}
    }
    try {
      await client.request('rtmpUnregisterRoom', {'chatId': chatId});
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    _updateSub?.cancel();
    _deviceChangeSub?.cancel();
    unawaited(_cleanupResources());
    super.dispose();
  }
}
