import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/client.dart';
import '../../ui/theme/window_chrome.dart';
import 'live_controller.dart';

/// 主窗口与独立通话窗口（桌面端 IPC）及移动端最小化通话共享的全局活跃通话会话管理。
class LiveSessionManager extends ChangeNotifier {
  LiveSessionManager._();
  static final LiveSessionManager instance = LiveSessionManager._();

  // 移动端/进程内常驻通话控制器（最小化时不释放，挂断才销毁）。
  LiveCallController? _inProcessController;
  bool _sheetExpanded = false;

  // 桌面端独立窗口 IPC 状态与连接。
  ServerSocket? _ipcServer;
  Socket? _ipcClient;
  StreamSubscription<String>? _ipcSub;

  // 统一给主窗口顶部状态条、悬浮球展示的当前活跃通话摘要。
  bool _active = false;
  bool _detachedDesktop = false;
  String _chatId = '';
  int _chatType = 2;
  String _roomId = '';
  String _title = '';
  String _avatarUrl = '';
  int _participantCount = 1;
  bool _muted = true;
  bool _speaking = false;
  LiveConnectionState _connectionState = LiveConnectionState.connected;
  bool _speakerphoneOn = true;

  void Function(String chatId, int chatType)? onFocusMainRequested;
  void Function(String noticeKey)? onCallNotice;
  void Function(Map<String, dynamic> req)? onAutoMergeRequested;
  VoidCallback? onReopenMobileSheet;

  bool get hasActiveCall => _active;
  bool get isDetachedDesktop => _detachedDesktop;
  bool get isMobileMinimized =>
      _active && !_detachedDesktop && !_sheetExpanded && _inProcessController != null;
  bool get isSheetExpanded => _sheetExpanded;
  LiveCallController? get inProcessController => _inProcessController;

  String get chatId => _chatId;
  int get chatType => _chatType;
  String get roomId => _roomId;
  String get title => _title;
  String get avatarUrl => _avatarUrl;
  int get participantCount => _participantCount;
  bool get muted => _muted;
  bool get speaking => _speaking;
  LiveConnectionState get connectionState => _connectionState;
  bool get connecting => _connectionState == LiveConnectionState.connecting;
  bool get speakerphoneOn => _speakerphoneOn;

  /// 在桌面端通过独立 OS 窗口启动音视频通话，建立本机环回 JSON 通信以同步主窗口顶栏横幅。
  Future<bool> launchDesktopDetached({
    required String chatId,
    required int chatType,
    required String title,
    required String selfId,
    required String selfName,
    String selfAvatar = '',
    String roomId = '',
    String chatAvatar = '',
    List<String> inviteUserIds = const [],
    String? locale,
    String? theme,
    String? themeStyle,
    String? accent,
    String? prefsJson,
    String? deviceId,
    String? cacheDir,
    String? accountId,
  }) async {
    if (!Platform.isWindows) return false;
    // 若同一通话已在独立窗口中打开，直接唤起置前，避免重复弹窗。
    if (_active &&
        _detachedDesktop &&
        (_chatId == chatId || (roomId.isNotEmpty && _roomId == roomId))) {
      focusDetachedWindow();
      return true;
    }

    await _closeIpc();
    try {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      _ipcServer = server;
      server.listen(_handleDetachedSocket);
      final ok = await openNativeLiveWindow(
        chatId: chatId,
        chatType: chatType,
        title: title,
        selfId: selfId,
        selfName: selfName,
        selfAvatar: selfAvatar,
        roomId: roomId,
        inviteUserIds: inviteUserIds,
        ipcPort: server.port,
        locale: locale,
        theme: theme,
        themeStyle: themeStyle,
        accent: accent,
        prefsJson: prefsJson,
        deviceId: deviceId,
        cacheDir: cacheDir,
        accountId: accountId,
      );
      if (!ok) {
        await _closeIpc();
        return false;
      }
      _active = true;
      _detachedDesktop = true;
      _chatId = chatId;
      _chatType = chatType;
      _roomId = roomId;
      _title = title;
      _avatarUrl = chatAvatar.isNotEmpty ? chatAvatar : selfAvatar;
      _participantCount = 1;
      _muted = true;
      _speaking = false;
      _connectionState = LiveConnectionState.connecting;
      notifyListeners();
      return true;
    } catch (_) {
      await _closeIpc();
      return false;
    }
  }

  void _handleDetachedSocket(Socket socket) {
    _ipcSub?.cancel();
    _ipcClient?.destroy();
    _ipcClient = socket;
    _ipcSub = utf8.decoder
        .bind(socket)
        .transform(const LineSplitter())
        .listen(
          _onIpcLine,
          onDone: _onDetachedDisconnected,
          onError: (_) => _onDetachedDisconnected(),
        );
  }

  void _onIpcLine(String line) {
    if (line.trim().isEmpty) return;
    try {
      final map = jsonDecode(line);
      if (map is! Map<String, dynamic>) return;
      final type = map['type'] as String? ?? '';
      if (type == 'state') {
        _active = true;
        _detachedDesktop = true;
        _chatId = (map['chatId'] as String?) ?? _chatId;
        _roomId = (map['roomId'] as String?) ?? _roomId;
        _title = (map['title'] as String?) ?? _title;
        _participantCount = (map['count'] as num?)?.toInt() ?? _participantCount;
        _muted = map['muted'] == true;
        _speaking = map['speaking'] == true;
        final rawState = (map['connectionState'] as String?) ?? '';
        _connectionState = LiveConnectionState.values.firstWhere(
          (e) => e.name == rawState,
          orElse: () => map['connecting'] == true
              ? LiveConnectionState.connecting
              : LiveConnectionState.connected,
        );
        notifyListeners();
      } else if (type == 'closed') {
        final notice = (map['noticeKey'] as String?) ?? '';
        _onDetachedDisconnected();
        if (notice.isNotEmpty) {
          onCallNotice?.call(notice);
        }
      } else if (type == 'focusMain') {
        final targetId = (map['chatId'] as String?)?.trim() ?? _chatId;
        final targetType = (map['chatType'] as num?)?.toInt() ?? _chatType;
        focusDesktopWindow();
        onFocusMainRequested?.call(targetId, targetType);
      } else if (type == 'autoMerge') {
        onAutoMergeRequested?.call(map);
      }
    } catch (_) {}
  }

  void _onDetachedDisconnected() {
    if (!_detachedDesktop) return;
    _active = false;
    _detachedDesktop = false;
    _chatId = '';
    _roomId = '';
    _title = '';
    _avatarUrl = '';
    _connectionState = LiveConnectionState.ended;
    unawaited(_closeIpc());
    notifyListeners();
  }

  void _sendCommand(Map<String, dynamic> cmd) {
    final sock = _ipcClient;
    if (sock == null) return;
    try {
      sock.write('${jsonEncode(cmd)}\n');
    } catch (_) {}
  }

  void focusDetachedWindow() {
    if (_detachedDesktop) {
      _sendCommand({'cmd': 'focus'});
    } else if (isMobileMinimized) {
      onReopenMobileSheet?.call();
    }
  }

  /// 在移动端/进程内启动或复用通话控制器，支持最小化到顶栏胶囊与悬浮球后继续保持通话。
  LiveCallController startOrAttachInProcess({
    required CoreClient client,
    required String chatId,
    required int chatType,
    required String initialTitle,
    required String selfId,
    required String selfName,
    String selfAvatar = '',
    String chatAvatar = '',
    String initialRoomId = '',
    String preferredMicId = '',
    List<String> inviteUserIds = const [],
    bool enableLiveKit = true,
  }) {
    final existing = _inProcessController;
    if (existing != null &&
        existing.state != LiveConnectionState.ended &&
        existing.chatId == chatId &&
        (initialRoomId.isEmpty || existing.roomId == initialRoomId)) {
      _sheetExpanded = true;
      notifyListeners();
      return existing;
    }
    if (existing != null) {
      existing.removeListener(_syncFromInProcess);
      unawaited(existing.hangUp().then((_) => existing.dispose()));
    }
    final ctrl = LiveCallController(
      client: client,
      chatId: chatId,
      chatType: chatType,
      initialTitle: initialTitle,
      selfId: selfId,
      selfName: selfName,
      selfAvatar: selfAvatar,
      initialRoomId: initialRoomId,
      initialPreferredMicId: preferredMicId,
      enableLiveKit: enableLiveKit,
    );
    _inProcessController = ctrl;
    _active = true;
    _detachedDesktop = false;
    _sheetExpanded = true;
    _chatId = chatId;
    _roomId = initialRoomId;
    _title = initialTitle;
    _avatarUrl = chatAvatar.isNotEmpty ? chatAvatar : selfAvatar;
    ctrl.addListener(_syncFromInProcess);
    unawaited(
      ctrl.startOrJoin(
        inviteUserIds: inviteUserIds,
        customTitle: initialTitle,
      ),
    );
    _syncFromInProcess();
    return ctrl;
  }

  void _syncFromInProcess() {
    final ctrl = _inProcessController;
    if (ctrl == null) return;
    if (ctrl.state == LiveConnectionState.ended) {
      final notice = ctrl.exitNoticeKey;
      _clearInProcess(deferDispose: true);
      if (notice != null && notice.isNotEmpty) {
        onCallNotice?.call(notice);
      }
      return;
    }
    _active = true;
    _chatId = ctrl.chatId;
    _roomId = ctrl.roomId;
    _title = ctrl.title;
    _participantCount = ctrl.participants.length;
    _muted = ctrl.muted;
    _speaking = ctrl.participants.isNotEmpty && ctrl.participants.first.speaking;
    _connectionState = ctrl.state;
    _speakerphoneOn = ctrl.settings.speakerphoneOn;
    notifyListeners();
  }

  void setMobileSheetExpanded(bool expanded) {
    if (_sheetExpanded == expanded) return;
    _sheetExpanded = expanded;
    notifyListeners();
  }

  Future<void> toggleMuteActive() async {
    if (_detachedDesktop) {
      _sendCommand({'cmd': 'toggleMute'});
      return;
    }
    await _inProcessController?.toggleMute();
  }

  Future<void> toggleSpeakerphoneActive() async {
    await _inProcessController?.toggleSpeakerphone();
  }

  Future<void> hangUpActive() async {
    if (_detachedDesktop) {
      _sendCommand({'cmd': 'hangUp'});
      return;
    }
    final ctrl = _inProcessController;
    if (ctrl != null) {
      await ctrl.hangUp();
      _clearInProcess();
    }
  }

  void _clearInProcess({bool deferDispose = false}) {
    final ctrl = _inProcessController;
    _inProcessController = null;
    if (ctrl != null) {
      ctrl.removeListener(_syncFromInProcess);
      if (deferDispose) {
        scheduleMicrotask(ctrl.dispose);
      } else {
        ctrl.dispose();
      }
    }
    _active = false;
    _sheetExpanded = false;
    _chatId = '';
    _roomId = '';
    _title = '';
    _avatarUrl = '';
    _connectionState = LiveConnectionState.ended;
    notifyListeners();
  }

  Future<void> _closeIpc() async {
    await _ipcSub?.cancel();
    _ipcSub = null;
    try {
      _ipcClient?.destroy();
    } catch (_) {}
    _ipcClient = null;
    try {
      await _ipcServer?.close();
    } catch (_) {}
    _ipcServer = null;
  }
}
