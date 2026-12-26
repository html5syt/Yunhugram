import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../../app/controller.dart';
import '../../l10n/strings.dart';
import '../../ui/progress.dart';
import '../../ui/theme/preferences.dart';
import '../../ui/theme/theme.dart';
import '../../ui/theme/window_chrome.dart';
import 'live_call_page.dart';
import 'live_controller.dart';

/// Windows 桌面端独立音视频通话窗口应用入口（由 `--live-window=<base64url>` 拉起）。
/// 通过本机环回 TCP JSON 与主窗口同步活跃通话横幅状态，并接收主窗口的置前/静音/挂断指令。
class DetachedLiveWindowApp extends StatefulWidget {
  const DetachedLiveWindowApp({required this.launch, super.key});

  final DetachedLiveLaunch launch;

  @override
  State<DetachedLiveWindowApp> createState() => _DetachedLiveWindowAppState();
}

class _DetachedLiveWindowAppState extends State<DetachedLiveWindowApp> {
  late final AppController _app;
  LiveCallController? _live;
  Socket? _ipc;
  StreamSubscription<String>? _ipcSub;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    final l = widget.launch;
    _app = AppController(
      enforceInstanceLock: false,
      detachedWindow: true,
      initialLocale: l.locale,
      initialTheme: l.theme,
      initialThemeStyle: l.themeStyle,
      initialAccent: l.accent,
      initialPrefsJson: l.prefsJson,
      initialDeviceId: l.deviceId,
      initialCacheDir: l.cacheDir,
      initialAccountId: l.accountId,
      initialUserName: l.selfName,
      initialUserAvatar: l.selfAvatar,
    );
    _app.addListener(_onAppReady);
    unawaited(_app.initialize());
    unawaited(_connectIpc(l.ipcPort));
  }

  void _onAppReady() {
    if (_live != null || _app.phase != AppPhase.home || _app.client == null) {
      return;
    }
    final l = widget.launch;
    final ctrl = LiveCallController(
      client: _app.client!,
      chatId: l.chatId,
      chatType: l.chatType,
      initialTitle: l.title,
      selfId: l.selfId.isNotEmpty ? l.selfId : (_app.activeAccountId ?? ''),
      selfName: l.selfName.isNotEmpty
          ? l.selfName
          : ((_app.user?['name'] as String?) ?? ''),
      selfAvatar: l.selfAvatar.isNotEmpty
          ? l.selfAvatar
          : ((_app.user?['avatarUrl'] as String?) ?? ''),
      initialRoomId: l.roomId,
      initialPreferredMicId: _app.preferences.preferredMicId,
      onAutoMergeRequested: (req) {
        _sendIpc({'type': 'autoMerge', ...req.toJson()});
      },
    );
    ctrl.addListener(_pushIpcState);
    _live = ctrl;
    unawaited(
      ctrl.startOrJoin(
        inviteUserIds: l.inviteUserIds,
        customTitle: l.title,
      ),
    );
    _pushIpcState();
    if (mounted) setState(() {});
  }

  Future<void> _connectIpc(int port) async {
    if (port <= 0) return;
    try {
      final sock = await Socket.connect(
        InternetAddress.loopbackIPv4,
        port,
        timeout: const Duration(seconds: 3),
      );
      _ipc = sock;
      _ipcSub = utf8.decoder
          .bind(sock)
          .transform(const LineSplitter())
          .listen(_onMainCommand, onDone: () => _ipc = null, onError: (_) {});
      _pushIpcState();
    } catch (_) {}
  }

  void _onMainCommand(String line) {
    try {
      final msg = jsonDecode(line);
      if (msg is! Map<String, dynamic>) return;
      switch (msg['cmd']) {
        case 'focus':
          focusDesktopWindow();
        case 'toggleMute':
          unawaited(_live?.toggleMute());
        case 'hangUp':
          unawaited(_hangUpAndExit());
      }
    } catch (_) {}
  }

  void _sendIpc(Map<String, dynamic> payload) {
    final sock = _ipc;
    if (sock == null) return;
    try {
      sock.write('${jsonEncode(payload)}\n');
    } catch (_) {}
  }

  void _pushIpcState() {
    final ctrl = _live;
    if (ctrl == null) return;
    if (ctrl.state == LiveConnectionState.ended && !ctrl.kickedDuplicate && !_closing) {
      _closing = true;
      unawaited(_flushAndCloseWindow(noticeKey: ctrl.exitNoticeKey));
      return;
    }
    _sendIpc({
      'type': 'state',
      'roomId': ctrl.roomId,
      'title': ctrl.title,
      'count': ctrl.participants.length,
      'muted': ctrl.muted,
      'speaking':
          ctrl.participants.isNotEmpty && ctrl.participants.first.speaking,
      'connecting': ctrl.state == LiveConnectionState.connecting,
      'connectionState': ctrl.state.name,
    });
  }

  Future<void> _flushAndCloseWindow({String? noticeKey}) async {
    _sendIpc({
      'type': 'closed',
      'noticeKey': ?noticeKey,
    });
    try {
      await _ipc?.flush();
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 120));
    closeDesktopWindow();
  }

  Future<void> _hangUpAndExit() async {
    if (_closing) return;
    _closing = true;
    try {
      await _live?.hangUp();
    } catch (_) {}
    await _flushAndCloseWindow(noticeKey: _live?.exitNoticeKey);
  }

  @override
  void dispose() {
    _sendIpc({'type': 'closed'});
    unawaited(_ipcSub?.cancel());
    try {
      _ipc?.destroy();
    } catch (_) {}
    _live?.removeListener(_pushIpcState);
    _live?.dispose();
    _app.removeListener(_onAppReady);
    _app.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _app,
    builder: (context, _) {
      final s = Strings(_app.locale);
      final title = widget.launch.title.isNotEmpty
          ? widget.launch.title
          : s('liveVideoChat');
      setDesktopWindowTitle(title);
      return WidgetsApp(
        title: title,
        color: const Color(0xff131c26),
        debugShowCheckedModeBanner: false,
        builder: (context, child) {
          final palette = tgAccentPalette(
            Brightness.dark,
            _app.accent,
            style: _app.themeStyle,
            desktop: true,
          );
          syncDesktopWindowChrome(palette);
          return TgPreferences(
            data: _app.preferences,
            child: TgTheme(
              palette: palette,
              child: DefaultTextStyle(
                style: Tg.text(14, color: const Color(0xffffffff)),
                child: child!,
              ),
            ),
          );
        },
        onGenerateRoute: (settings) => PageRouteBuilder<void>(
          settings: settings,
          pageBuilder: (context, _, _) {
            final ctrl = _live;
            if (ctrl == null) {
              return const ColoredBox(
                color: Color(0xff131c26),
                child: Center(child: TgProgress()),
              );
            }
            return LiveCallPage(
              client: _app.client!,
              strings: s,
              chatId: widget.launch.chatId,
              chatType: widget.launch.chatType,
              initialTitle: widget.launch.title,
              selfId: ctrl.selfId,
              selfName: ctrl.selfName,
              selfAvatar: ctrl.selfAvatar,
              initialRoomId: widget.launch.roomId,
              externalController: ctrl,
              detachedWindow: true,
              onFocusMain: () => _sendIpc({'type': 'focusMain', 'chatId': widget.launch.chatId, 'chatType': widget.launch.chatType}),
              onWindowClosed: () => unawaited(_hangUpAndExit()),
            );
          },
        ),
      );
    },
  );
}
