import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

import '../../core/client.dart';
import 'live_media.dart';
import 'live_models.dart';

enum LiveConnectionState { connecting, connected, reconnecting, ended }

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
  final bool enableLiveKit;

  StreamSubscription<Map<String, dynamic>>? _updateSub;
  StreamSubscription<List<lk.MediaDevice>>? _deviceChangeSub;
  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _roomListener;
  lk.LocalTrackPublication<lk.LocalVideoTrack>? _screenPub;
  lk.LocalTrackPublication<lk.LocalAudioTrack>? _screenAudioPub;
  lk.LocalVideoTrack? _screenVideoTrack;
  lk.LocalAudioTrack? _screenAudioTrack;

  Timer? _meterTimer;
  Timer? _durationTimer;
  Timer? _pttReleaseTimer;
  Timer? _rtmpPollTimer;
  bool _disposed = false;

  String _roomId;
  String _title;
  String _joinToken = '';
  String _serverUrl = 'wss://livekit.jwznb.com';
  LiveConnectionState _state = LiveConnectionState.connecting;
  String? _error;
  String? _priorityNotice;

  bool _muted = true;
  bool _cameraOn = false;
  bool _screenOn = false;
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
  String get serverUrl => _serverUrl;
  LiveConnectionState get state => _state;
  String? get error => _error;
  String? get priorityNotice => _priorityNotice;
  bool get muted => _muted;
  bool get cameraOn => _cameraOn;
  bool get screenOn => _screenOn;
  bool get recording => _recording;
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

  /// 当前正在展示的主视频轨道（优先远端视频，其次本地共享/摄像头）。
  LiveParticipant? get primaryVideoParticipant {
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
    notifyListeners();

    if (enableLiveKit) {
      unawaited(refreshAudioDevices());
    }

    try {
      final Map<String, dynamic> res;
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
      _joinToken = (res['joinToken'] as String?)?.trim() ?? '';
      final url = (res['serverUrl'] as String?)?.trim() ?? '';
      if (url.isNotEmpty) _serverUrl = url;

      await _registerRtmpRoute();
      await _connectLiveKitRoom();

      if (_disposed) return;
      _state = LiveConnectionState.connected;
      _startTimers();
      _syncParticipantsFromRoom();
      notifyListeners();
    } on ClientError catch (e) {
      if (_disposed) return;
      _error = e.message;
      _state = LiveConnectionState.connected;
      await _registerRtmpRoute();
      _startTimers();
      notifyListeners();
    } catch (e) {
      if (_disposed) return;
      _error = e.toString();
      _state = LiveConnectionState.connected;
      await _registerRtmpRoute();
      _startTimers();
      notifyListeners();
    }
  }

  Future<void> _connectLiveKitRoom() async {
    if (!enableLiveKit || _joinToken.isEmpty || _serverUrl.isEmpty) return;
    try {
      final room = lk.Room(
        roomOptions: lk.RoomOptions(
          adaptiveStream: true,
          dynacast: true,
          defaultAudioCaptureOptions: LiveMediaBridge.buildAudioOptions(
            _settings,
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
          notifyListeners();
        })
        ..on<lk.RoomReconnectedEvent>((_) {
          if (_disposed) return;
          _state = LiveConnectionState.connected;
          _syncParticipantsFromRoom();
          notifyListeners();
        })
        ..on<lk.RoomDisconnectedEvent>((_) {
          if (_disposed || _state == LiveConnectionState.ended) return;
          _syncParticipantsFromRoom();
          notifyListeners();
        });

      await room.connect(_serverUrl, _joinToken);
      if (_disposed) {
        await room.disconnect();
        await room.dispose();
        return;
      }
      _syncParticipantsFromRoom();
    } catch (e) {
      _error = e.toString();
    }
  }

  void _syncParticipantsFromRoom() {
    final room = _room;
    if (room == null) {
      _updateSelfParticipant();
      return;
    }
    final list = <LiveParticipant>[];
    final local = room.localParticipant;
    final localVideo = _extractVideoTrack(local) ?? _screenVideoTrack;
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
        videoTrack: localVideo,
      ),
    );
    for (final remote in room.remoteParticipants.values) {
      final meta = _parseParticipantMeta(remote.metadata);
      final name = remote.name.trim().isNotEmpty
          ? remote.name.trim()
          : (meta.nickname.isNotEmpty ? meta.nickname : remote.identity);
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
          avatar: meta.avatar,
          muted: remote.isMuted,
          speaking: remote.isSpeaking,
          cameraOn: hasCam,
          screenOn: hasScreen,
          audioLevel: remote.audioLevel,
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

  /// 应用最新 RTMP 状态并执行优先级仲裁：外部推流出现画面时自动关闭屏幕共享与摄像头。
  void _applyRtmpStatus(RtmpServerStatus next) {
    _rtmpStatus = next;
    if (rtmpHasVideoInput) {
      var changed = false;
      if (_screenOn) {
        unawaited(stopScreenShare());
        changed = true;
      }
      if (_cameraOn) {
        unawaited(_disableCameraInternal());
        changed = true;
      }
      if (changed) {
        _priorityNotice = 'livePriorityBlockedByRtmp';
      }
    } else if (_priorityNotice == 'livePriorityBlockedByRtmp') {
      _priorityNotice = null;
    }
    _syncParticipantsFromRoom();
    notifyListeners();
  }

  /// 外部测试或模拟状态注入 RTMP 状态（用于验证优先级规则）。
  @visibleForTesting
  void applyRtmpStatusForTest(RtmpServerStatus next) => _applyRtmpStatus(next);

  void clearPriorityNotice() {
    if (_priorityNotice == null) return;
    _priorityNotice = null;
    notifyListeners();
  }

  Future<void> refreshAudioDevices() async {
    if (_disposed || !enableLiveKit) return;
    final outputs = await LiveMediaBridge.listAudioOutputs();
    final inputs = await LiveMediaBridge.listAudioInputs();
    if (_disposed) return;
    _audioOutputs = outputs;
    _audioInputs = inputs;
    notifyListeners();
  }

  Future<void> selectSpeaker(LiveAudioDevice? device) async {
    if (_disposed) return;
    _settings = _settings.copyWith(
      speakerId: device?.id ?? '',
      speaker: device?.label ?? '',
    );
    if (enableLiveKit && device != null) {
      await LiveMediaBridge.selectAudioOutput(device);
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
    if (enableLiveKit && device != null) {
      await LiveMediaBridge.selectAudioInput(
        device,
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
    _muted = nextMuted;
    if (enableLiveKit && _room?.localParticipant != null) {
      try {
        await _room!.localParticipant!.setMicrophoneEnabled(
          !nextMuted,
          audioCaptureOptions: LiveMediaBridge.buildAudioOptions(_settings),
        );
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
        _priorityNotice = 'livePriorityBlockedByRtmp';
        notifyListeners();
        return false;
      }
      if (_screenOn) {
        _priorityNotice = 'livePriorityBlockedByScreen';
        notifyListeners();
        return false;
      }
      _cameraOn = true;
      _priorityNotice = null;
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

  Future<void> _disableCameraInternal() async {
    if (!_cameraOn) return;
    _cameraOn = false;
    if (enableLiveKit && _room?.localParticipant != null) {
      try {
        await _room!.localParticipant!.setCameraEnabled(false);
      } catch (_) {}
    }
  }

  /// 开启真实屏幕共享（视作摄像头视频轨道发出）；受外部推流优先级限制，并自动关闭摄像头。
  Future<bool> startScreenShare({
    String? sourceId,
    bool captureSystemAudio = false,
  }) async {
    if (_disposed) return false;
    if (rtmpHasVideoInput) {
      _priorityNotice = 'livePriorityBlockedByRtmp';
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
        final local = _room?.localParticipant;
        if (local != null) {
          _screenPub = await local.publishVideoTrack(tracks.video);
          if (tracks.audio != null) {
            _screenAudioPub = await local.publishAudioTrack(tracks.audio!);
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
    await LiveMediaBridge.stopAndroidScreenShareService();
    if (_priorityNotice == 'livePriorityBlockedByScreen') {
      _priorityNotice = null;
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
    _recording = !_recording;
    notifyListeners();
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
      });
      if (!_disposed && res.isNotEmpty) {
        _applyRtmpStatus(RtmpServerStatus.fromJson(res));
      }
      return null;
    } on ClientError catch (e) {
      return e.message;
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
