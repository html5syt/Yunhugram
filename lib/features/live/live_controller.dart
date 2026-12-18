import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/client.dart';
import '../profile/windows_camera.dart';
import 'live_models.dart';

enum LiveConnectionState { connecting, connected, reconnecting, ended }

/// 管理单次云湖音视频通话：LiveKit 信令连接、摄像头/麦克风/录屏/录音状态、按住说话与本地 Rust RTMP 推流桥接。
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
  }

  final CoreClient client;
  final String chatId;
  final int chatType;
  final String initialTitle;
  final String selfId, selfName, selfAvatar;
  final String initialRoomId;

  StreamSubscription<Map<String, dynamic>>? _updateSub;
  WebSocket? _livekitWs;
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

  bool _muted = true;
  bool _cameraOn = false;
  bool _screenOn = false;
  bool _recording = false;
  bool _pttPressed = false;
  int _elapsedSeconds = 0;
  double _audioLevel = 0.0;

  WindowsCameraSession? _winCamera;
  LiveCallSettings _settings = const LiveCallSettings();
  RtmpServerStatus _rtmpStatus = const RtmpServerStatus();
  List<LiveParticipant> _participants = const [];

  String get roomId => _roomId;
  String get title => _title;
  String get serverUrl => _serverUrl;
  LiveConnectionState get state => _state;
  String? get error => _error;
  bool get muted => _muted;
  bool get cameraOn => _cameraOn;
  bool get screenOn => _screenOn;
  bool get recording => _recording;
  int get elapsedSeconds => _elapsedSeconds;
  double get audioLevel => _audioLevel;
  WindowsCameraSession? get winCamera => _winCamera;
  LiveCallSettings get settings => _settings;
  RtmpServerStatus get rtmpStatus => _rtmpStatus;
  RtmpRoomStatus? get currentRtmpRoom => _rtmpStatus.roomFor(chatId);
  List<LiveParticipant> get participants => _participants;

  /// RTMP 推流是否已连接且正作为摄像头画面输出（严格遵循摄像头开启状态）。
  bool get rtmpCameraFeedActive =>
      _cameraOn &&
      _rtmpStatus.running &&
      (currentRtmpRoom?.publisherConnected ?? false);

  /// RTMP 推流已接入但摄像头尚未打开。
  bool get rtmpStreamReadyMuted =>
      !_cameraOn &&
      _rtmpStatus.running &&
      (currentRtmpRoom?.publisherConnected ?? false);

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
      await _connectLiveKitIfPossible();

      if (_disposed) return;
      _state = LiveConnectionState.connected;
      _startTimers();
      notifyListeners();
    } on ClientError catch (e) {
      if (_disposed) return;
      // 接口失败时保留错误提示，仍注册本地 RTMP 路由以便用户排查或重试。
      _error = e.message;
      _state = LiveConnectionState.connected;
      await _registerRtmpRoute();
      _startTimers();
      notifyListeners();
    } catch (_) {
      if (_disposed) return;
      _state = LiveConnectionState.connected;
      await _registerRtmpRoute();
      _startTimers();
      notifyListeners();
    }
  }

  Future<void> _connectLiveKitIfPossible() async {
    if (_joinToken.isEmpty) return;
    try {
      final uri = Uri.parse(_serverUrl).replace(
        path: '/rtc',
        queryParameters: {
          'access_token': _joinToken,
          'auto_subscribe': '1',
          'sdk': 'flutter',
          'protocol': '12',
        },
      );
      _livekitWs = await WebSocket.connect(
        uri.toString(),
      ).timeout(const Duration(seconds: 6));
      _livekitWs?.listen(
        (_) {},
        onDone: () {
          _livekitWs = null;
        },
        onError: (_) {
          _livekitWs = null;
        },
      );
    } catch (_) {
      _livekitWs = null;
    }
  }

  void _startTimers() {
    _durationTimer?.cancel();
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed) return;
      _elapsedSeconds++;
      notifyListeners();
    });
    _meterTimer?.cancel();
    final rng = math.Random();
    _meterTimer = Timer.periodic(const Duration(milliseconds: 120), (_) {
      if (_disposed) return;
      final speaking = !_muted || _pttPressed;
      final target = speaking ? (0.18 + rng.nextDouble() * 0.72) : 0.0;
      _audioLevel = _audioLevel * 0.55 + target * 0.45;
      _updateSelfParticipant(speaking: speaking && _audioLevel > 0.25);
      notifyListeners();
    });
    _rtmpPollTimer?.cancel();
    _rtmpPollTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_disposed || !_rtmpStatus.running) return;
      unawaited(refreshRtmpStatus());
    });
  }

  void _onCoreUpdate(Map<String, dynamic> event) {
    if (_disposed) return;
    final type = event['@type'];
    if (type == 'updateRtmpStatus') {
      _rtmpStatus = RtmpServerStatus.fromJson(event);
      notifyListeners();
    } else if (type == 'updateLive') {
      unawaited(refreshRoomInfo());
    }
  }

  void _updateSelfParticipant({bool? speaking}) {
    if (_participants.isEmpty) return;
    final first = _participants.first;
    if (!first.isSelf) return;
    _participants = [
      first.copyWith(
        muted: _muted && !_pttPressed,
        speaking: speaking ?? first.speaking,
        cameraOn: _cameraOn,
        screenOn: _screenOn,
      ),
      ..._participants.skip(1),
    ];
  }

  Future<void> refreshRoomInfo() async {
    if (_disposed || _roomId.isEmpty) return;
    try {
      final res = await client.request('getLiveRoomInfo', {'roomId': _roomId});
      if (_disposed) return;
      final room = res['room'];
      if (room is Map<String, dynamic>) {
        final t = (room['title'] as String?)?.trim() ?? '';
        if (t.isNotEmpty) _title = t;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> editTitle(String newTitle) async {
    final trimmed = newTitle.trim();
    if (_disposed || trimmed.isEmpty) return;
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
    if (_disposed || userIds.isEmpty) return;
    try {
      await client.request('createOrInviteLiveRoom', {
        'chatId': chatId,
        'chatType': chatType,
        'roomId': _roomId,
        'title': _title,
        'userIds': userIds,
      });
    } catch (_) {}
  }

  void toggleMute() {
    if (_disposed) return;
    _muted = !_muted;
    _updateSelfParticipant(speaking: !_muted);
    notifyListeners();
  }

  /// 按住说话热键按下与释放（按配置应用释放延迟）。
  void handleKeyEvent(KeyEvent event) {
    if (_disposed || !_settings.pushToTalk) return;
    if (event.logicalKey != _settings.shortcutKey) return;
    if (event is KeyDownEvent) {
      _pttReleaseTimer?.cancel();
      if (!_pttPressed) {
        _pttPressed = true;
        _updateSelfParticipant(speaking: true);
        notifyListeners();
      }
    } else if (event is KeyUpEvent && _pttPressed) {
      _pttReleaseTimer?.cancel();
      final delay = Duration(milliseconds: _settings.releaseDelayMs);
      if (delay == Duration.zero) {
        _pttPressed = false;
        _updateSelfParticipant(speaking: !_muted);
        notifyListeners();
      } else {
        _pttReleaseTimer = Timer(delay, () {
          if (_disposed) return;
          _pttPressed = false;
          _updateSelfParticipant(speaking: !_muted);
          notifyListeners();
        });
      }
    }
  }

  Future<void> toggleCamera() async {
    if (_disposed) return;
    _cameraOn = !_cameraOn;
    // RTMP 推流已接入时直接以 RTMP 作为摄像头画面；否则使用本机真实摄像头。
    if (_cameraOn && !rtmpCameraFeedActive && Platform.isWindows) {
      _winCamera = await WindowsCameraService.start(deviceIndex: 0);
    } else if (!_cameraOn && _winCamera != null) {
      _winCamera = null;
      await WindowsCameraService.stop();
    }
    if (_disposed) return;
    _updateSelfParticipant();
    notifyListeners();
  }

  void toggleScreenShare() {
    if (_disposed) return;
    _screenOn = !_screenOn;
    _updateSelfParticipant();
    notifyListeners();
  }

  void toggleRecording() {
    if (_disposed) return;
    _recording = !_recording;
    notifyListeners();
  }

  void updateSettings(LiveCallSettings next) {
    if (_disposed) return;
    _settings = next;
    notifyListeners();
  }

  Future<void> _registerRtmpRoute() async {
    try {
      final res = await client.request('rtmpRegisterRoom', {
        'chatId': chatId,
        'roomId': _roomId,
      });
      if (!_disposed && res.isNotEmpty) {
        _rtmpStatus = RtmpServerStatus.fromJson(res);
      }
    } catch (_) {}
  }

  Future<void> refreshRtmpStatus() async {
    if (_disposed) return;
    try {
      final res = await client.request('rtmpGetStatus', {'chatId': chatId});
      if (!_disposed && res.isNotEmpty) {
        _rtmpStatus = RtmpServerStatus.fromJson(res);
        notifyListeners();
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
        _rtmpStatus = RtmpServerStatus.fromJson(res);
        notifyListeners();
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
        _rtmpStatus = RtmpServerStatus.fromJson(res);
        notifyListeners();
      }
      return null;
    } on ClientError catch (e) {
      return e.message;
    }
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
    try {
      await _livekitWs?.close();
    } catch (_) {}
    _livekitWs = null;
    if (_winCamera != null) {
      _winCamera = null;
      unawaited(WindowsCameraService.stop());
    }
    // 注销当前通话的 RTMP 路由；若所有活跃通话均已结束，Rust 侧自动停止 RTMP 服务释放资源。
    try {
      await client.request('rtmpUnregisterRoom', {'chatId': chatId});
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    _updateSub?.cancel();
    unawaited(_cleanupResources());
    super.dispose();
  }
}
