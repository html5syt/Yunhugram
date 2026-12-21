import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../app/controller.dart';
import '../../core/client.dart';
import '../../core/system_ui.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/controls/menu.dart';
import '../../ui/dialogs.dart';
import '../../ui/motion.dart';
import '../../ui/page_route.dart';
import '../../ui/theme/preferences.dart';
import '../../ui/theme/theme.dart';
import '../../ui/theme/window_chrome.dart';
import '../../ui/toast.dart';
import 'live_call_controls.dart';
import 'live_call_stage.dart';
import 'live_controller.dart';
import 'live_models.dart';
import 'live_invite_dialog.dart';
import 'live_media.dart';
import 'live_record_dialog.dart';
import 'live_rtmp_dialog.dart';
import 'live_screen_source_dialog.dart';
import 'live_session_manager.dart';
import 'live_settings_dialog.dart';

/// 打开 Telegram 风格音视频通话：
/// 1) Windows 横屏桌面端：启动独立 OS 窗口，主窗口通过顶栏横幅控制；
/// 2) 移动端/竖屏：进程内常驻通话控制器 + 圆角底部弹窗（支持最小化到顶栏胶囊与悬浮球）；
/// 3) 非 Windows 桌面或测试环境：页面内打开通话视图。
Future<void> openLiveCallPage({
  required BuildContext context,
  required CoreClient client,
  required Strings strings,
  required String chatId,
  required int chatType,
  required String initialTitle,
  required String selfId,
  required String selfName,
  String selfAvatar = '',
  String chatAvatar = '',
  String initialRoomId = '',
  List<String> inviteUserIds = const [],
}) async {
  final isDesktopPlatform =
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;
  if (Platform.isWindows) {
    final snap = AppController.latestDetachedSnapshot;
    final launched = await LiveSessionManager.instance.launchDesktopDetached(
      chatId: chatId,
      chatType: chatType,
      title: initialTitle,
      selfId: selfId,
      selfName: selfName,
      selfAvatar: selfAvatar,
      chatAvatar: chatAvatar,
      roomId: initialRoomId,
      inviteUserIds: inviteUserIds,
      locale: snap?.locale,
      theme: snap?.theme,
      themeStyle: snap?.themeStyle,
      accent: snap?.accent,
      prefsJson: snap?.prefsJson,
      deviceId: snap?.deviceId,
      cacheDir: snap?.cacheDir,
      accountId: snap?.accountId,
    );
    if (launched) return;
  }

  if (!context.mounted) return;
  if (!isDesktopPlatform) {
    final ctrl = LiveSessionManager.instance.startOrAttachInProcess(
      client: client,
      chatId: chatId,
      chatType: chatType,
      initialTitle: initialTitle,
      selfId: selfId,
      selfName: selfName,
      selfAvatar: selfAvatar,
      chatAvatar: chatAvatar,
      initialRoomId: initialRoomId,
      preferredMicId: TgPreferences.readOf(context).preferredMicId,
      inviteUserIds: inviteUserIds,
    );
    await openMobileLiveCallSheet(
      context: context,
      controller: ctrl,
      strings: strings,
    );
    return;
  }

  await pushTgPage<void>(
    context,
    (_) => LiveCallPage(
      client: client,
      strings: strings,
      chatId: chatId,
      chatType: chatType,
      initialTitle: initialTitle,
      selfId: selfId,
      selfName: selfName,
      selfAvatar: selfAvatar,
      initialRoomId: initialRoomId,
      inviteUserIds: inviteUserIds,
    ),
  );
}

/// 竖屏/移动端圆角底部弹窗（对照 Telegram Android `image-12.jpg`）：
/// 下滑、点击遮罩或点击“消息”仅收起面板并最小化到顶栏胶囊与悬浮球，不挂断通话。
Future<void> openMobileLiveCallSheet({
  required BuildContext context,
  required LiveCallController controller,
  required Strings strings,
}) async {
  LiveSessionManager.instance.setMobileSheetExpanded(true);
  try {
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: strings('liveVideoChat'),
      barrierColor: const Color(0x88000000),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (dialogCtx, _, _) => _DraggableMobileLiveSheet(
        controller: controller,
        strings: strings,
        onDismiss: () => Navigator.maybePop(dialogCtx),
      ),
      transitionBuilder: (_, anim, _, child) => SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 1),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
        child: child,
      ),
    );
  } finally {
    LiveSessionManager.instance.setMobileSheetExpanded(false);
  }
}

class LiveCallPage extends StatefulWidget {
  const LiveCallPage({
    required this.client,
    required this.strings,
    required this.chatId,
    required this.chatType,
    required this.initialTitle,
    required this.selfId,
    required this.selfName,
    this.selfAvatar = '',
    this.initialRoomId = '',
    this.inviteUserIds = const [],
    this.externalController,
    this.enableLiveKit = true,
    this.detachedWindow = false,
    this.mobileSheet = false,
    this.mobileSheetTopInset = 0,
    this.onMobileSheetDragUpdate,
    this.onMobileSheetDragEnd,
    this.onFocusMain,
    this.onMinimize,
    this.onWindowClosed,
    super.key,
  });

  final CoreClient client;
  final Strings strings;
  final String chatId;
  final int chatType;
  final String initialTitle;
  final String selfId, selfName, selfAvatar;
  final String initialRoomId;
  final List<String> inviteUserIds;
  final LiveCallController? externalController;
  final bool enableLiveKit;
  final bool detachedWindow;
  final bool mobileSheet;
  final double mobileSheetTopInset;
  final ValueChanged<double>? onMobileSheetDragUpdate;
  final ValueChanged<double>? onMobileSheetDragEnd;
  final VoidCallback? onFocusMain;
  final VoidCallback? onMinimize;
  final VoidCallback? onWindowClosed;

  @override
  State<LiveCallPage> createState() => _LiveCallPageState();
}

class _LiveCallPageState extends State<LiveCallPage> {
  late final LiveCallController _ctrl;
  late final bool _ownsController;
  final _focusNode = FocusNode();
  bool _pinned = false;
  bool _sidebarOpen = true;
  bool _lastWideStage = false;
  double _sheetDragOffset = 0;
  final GlobalKey _stageCaptureKey = GlobalKey();
  Timer? _videoRecordTimer;
  bool _capturingVideoFrame = false;
  bool _closingPage = false;
  String? _fullscreenParticipantId;

  /// 仅关闭一次当前通话界面，避免挂断回调与状态变更重复弹出导致连带退出聊天页。
  void _closeCallSurface() {
    if (_closingPage || !mounted) return;
    _closingPage = true;
    if (widget.detachedWindow) {
      widget.onWindowClosed?.call();
      return;
    }
    if (widget.mobileSheet && widget.onMinimize != null) {
      widget.onMinimize!();
      return;
    }
    final route = ModalRoute.of(context);
    if (route != null && route.isCurrent) {
      Navigator.of(context).pop();
    }
  }

  double? _participantVideoAspect(LiveParticipant participant) {
    final track = participant.videoTrack;
    if (track == null) return null;
    try {
      final settings = track.mediaStreamTrack.getSettings();
      final w = (settings['width'] as num?)?.toDouble() ?? 0;
      final h = (settings['height'] as num?)?.toDouble() ?? 0;
      if (w > 0 && h > 0) return w / h;
    } catch (_) {}
    return participant.screenOn ? 16 / 9 : null;
  }

  Future<void> _enterFullscreen(LiveParticipant participant) async {
    if (!mounted) return;
    setState(() => _fullscreenParticipantId = participant.id);
    if (Platform.isWindows) {
      await setDesktopWindowFullscreen(true);
    } else if (Platform.isAndroid || Platform.isIOS) {
      await TgSystemUi.enterFullscreenMedia(
        aspectRatio: _participantVideoAspect(participant),
      );
    }
  }

  Future<void> _exitFullscreen() async {
    if (_fullscreenParticipantId == null) return;
    if (mounted) {
      setState(() => _fullscreenParticipantId = null);
    } else {
      _fullscreenParticipantId = null;
    }
    if (Platform.isWindows) {
      await setDesktopWindowFullscreen(false);
    } else if (Platform.isAndroid || Platform.isIOS) {
      await TgSystemUi.exitFullscreenMedia();
    }
  }

  @override
  void initState() {
    super.initState();
    final external = widget.externalController;
    if (external != null) {
      _ctrl = external;
      _ownsController = false;
    } else {
      _ownsController = true;
      _ctrl = LiveCallController(
        client: widget.client,
        chatId: widget.chatId,
        chatType: widget.chatType,
        initialTitle: widget.initialTitle,
        selfId: widget.selfId,
        selfName: widget.selfName,
        selfAvatar: widget.selfAvatar,
        initialRoomId: widget.initialRoomId,
        initialPreferredMicId: TgPreferences.readOf(context).preferredMicId,
        enableLiveKit: widget.enableLiveKit,
      );
      unawaited(
        _ctrl.startOrJoin(
          inviteUserIds: widget.inviteUserIds,
          customTitle: widget.initialTitle,
        ),
      );
    }
    _ctrl.addListener(_onControllerChanged);
  }

  void _onControllerChanged() {
    if (!mounted) return;
    if (widget.detachedWindow) {
      final wide = _ctrl.hasAnyVideoStage;
      if (wide != _lastWideStage) {
        _lastWideStage = wide;
        resizeDesktopWindow(wide ? 980 : 420, 640);
      }
    }
    if (_ctrl.state == LiveConnectionState.ended && !_ctrl.kickedDuplicate) {
      _closeCallSurface();
    }
  }

  @override
  void dispose() {
    _videoRecordTimer?.cancel();
    _videoRecordTimer = null;
    if (_fullscreenParticipantId != null) {
      unawaited(_exitFullscreen());
    }
    _ctrl.removeListener(_onControllerChanged);
    _focusNode.dispose();
    if (_ownsController) {
      _ctrl.dispose();
    }
    super.dispose();
  }

  void _togglePin() {
    setState(() => _pinned = !_pinned);
    setDesktopAlwaysOnTop(_pinned);
  }

  Future<void> _handleScreenShare() async {
    if (_ctrl.screenOn) {
      await _ctrl.stopScreenShare();
      return;
    }
    if (!_ctrl.canEnableScreenShare) {
      await _ctrl.startScreenShare();
      return;
    }
    if (LiveMediaBridge.isDesktop) {
      final picked = await showLiveScreenSourceDialog(
        context: context,
        strings: widget.strings,
      );
      if (!mounted || picked == null) return;
      await _ctrl.startScreenShare(
        sourceId: picked.sourceId,
        captureSystemAudio: picked.captureSystemAudio,
      );
      return;
    }
    await _ctrl.startScreenShare(captureSystemAudio: Platform.isAndroid);
  }

  Future<void> _openDesktopMenu(BuildContext anchor) async {
    final s = widget.strings;
    final action = await showTgMenu(
      anchor,
      [
        if (_ctrl.isRoomOwner)
          TgMenuItem('title', s('liveEditTitle'), 'msg_edit'),
        TgMenuItem(
          'record',
          s(_ctrl.recording ? 'liveStopRecording' : 'liveStartRecording'),
          'input_mic',
        ),
        TgMenuItem('rtmp', s('liveStreamOtherApps'), 'msg_video'),
        TgMenuItem('settings', s('liveSettings'), 'msg_settings'),
        if (_ctrl.isRoomOwner)
          TgMenuItem(
            'end',
            s('liveEndVideoChat'),
            'msg_delete',
            destructive: true,
          ),
      ],
      label: s('more'),
    );
    await _runMenuAction(action);
  }

  Future<void> _openMobileMenu(BuildContext anchor) async {
    final action = await showMobileLiveMenu(
      context: context,
      anchor: anchor,
      controller: _ctrl,
      strings: widget.strings,
    );
    await _runMenuAction(action);
  }

  Future<void> _runMenuAction(String? action) async {
    if (!mounted || action == null) return;
    final s = widget.strings;
    switch (action) {
      case 'audio':
        await _ctrl.toggleSpeakerphone();
      case 'noise':
        await _ctrl.setNoiseSuppression(!_ctrl.settings.noiseSuppression);
      case 'screen':
        await _handleScreenShare();
      case 'title':
        if (_ctrl.isRoomOwner) await _editTitleDialog();
      case 'record':
        await _handleRecordAction();
      case 'rtmp':
        await showLiveRtmpDialog(
          context: context,
          controller: _ctrl,
          strings: s,
        );
      case 'settings':
        await showLiveSettingsDialog(
          context: context,
          controller: _ctrl,
          strings: s,
          onEndCall: _ctrl.isRoomOwner ? _confirmAndEndCall : null,
        );
      case 'end':
        if (_ctrl.isRoomOwner) await _confirmAndEndCall();
    }
  }

  Future<void> _handleRecordAction() async {
    final s = widget.strings;
    if (_ctrl.recording) {
      _videoRecordTimer?.cancel();
      _videoRecordTimer = null;
      final saved = await _ctrl.stopRecording();
      if (mounted && saved != null && saved.isNotEmpty) {
        showTgToast(context, '${s('liveRecordSaved')}：$saved');
      } else if (mounted) {
        showTgToast(context, s('liveRecordSaved'));
      }
      return;
    }
    final cfg = await showLiveRecordDialog(
      context: context,
      strings: s,
      defaultTitle: _ctrl.title,
    );
    if (cfg == null || !mounted) return;
    final ok = await _ctrl.startRecording(
      path: cfg.savePath,
      title: cfg.title,
      recordVideo: cfg.recordVideo,
      landscape: cfg.landscape,
      fps: 10,
    );
    if (!mounted) return;
    if (!ok) {
      showTgToast(context, s('liveRecordFailed'));
      return;
    }
    if (cfg.recordVideo) {
      _startVideoCaptureLoop();
    }
  }

  void _startVideoCaptureLoop() {
    _videoRecordTimer?.cancel();
    unawaited(_captureStageFrame());
    _videoRecordTimer = Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => unawaited(_captureStageFrame()),
    );
  }

  Future<void> _captureStageFrame() async {
    if (!mounted || !_ctrl.recording || !_ctrl.recordingVideo || _capturingVideoFrame) {
      return;
    }
    _capturingVideoFrame = true;
    try {
      // 等待当前帧绘制完成后再截屏，避免因顶栏红点动画脏标记导致画面持续被跳过。
      await SchedulerBinding.instance.endOfFrame;
      if (!mounted || !_ctrl.recording || !_ctrl.recordingVideo) return;
      final ro = _stageCaptureKey.currentContext?.findRenderObject();
      if (ro is! RenderRepaintBoundary || !ro.hasSize || ro.size.isEmpty) return;
      final img = await ro.toImage(pixelRatio: 1.0);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      final w = img.width;
      final h = img.height;
      img.dispose();
      if (bytes != null && mounted && _ctrl.recording) {
        await _ctrl.pushRecordVideoFrame(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          w,
          h,
        );
      }
    } catch (_) {
    } finally {
      _capturingVideoFrame = false;
    }
  }

  Future<void> _editTitleDialog() async {
    final s = widget.strings;
    final edit = TextEditingController(text: _ctrl.title);
    final focus = FocusNode();
    try {
      final result = await showTgPanel<String>(
        context,
        (panel) {
          final p = TgTheme.of(panel);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                s('liveEditTitle'),
                style: Tg.text(18, color: p.panel.ink, weight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: p.groupedSurface,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: EditableText(
                    controller: edit,
                    focusNode: focus,
                    autofocus: true,
                    style: Tg.text(15, color: p.panel.ink),
                    cursorColor: p.accentText,
                    backgroundCursorColor: p.secondaryText,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TgTextButton(
                    s('cancel'),
                    onPressed: () => Navigator.pop(panel),
                  ),
                  TgTextButton(
                    s('save'),
                    onPressed: () => Navigator.pop(panel, edit.text.trim()),
                  ),
                ],
              ),
            ],
          );
        },
        label: s('liveEditTitle'),
      );
      if (result != null && result.isNotEmpty) {
        await _ctrl.editTitle(result);
      }
    } finally {
      edit.dispose();
      focus.dispose();
    }
  }

  Future<void> _inviteUsers() async {
    final res = await showLiveInviteDialog(
      context: context,
      client: widget.client,
      strings: widget.strings,
      chatId: widget.chatId,
      chatType: widget.chatType,
      selfId: widget.selfId,
      showTitleInput: false,
      initialTitle: _ctrl.title,
    );
    if (res != null && res.userIds.isNotEmpty) {
      await _ctrl.inviteMore(res.userIds);
    }
  }

  Future<void> _confirmAndEndCall() async {
    final s = widget.strings;
    final ok = await confirmTg(
      context,
      s,
      s('liveEndVideoChat'),
      s('liveEndConfirm'),
      action: 'liveEndVideoChat',
    );
    if (!ok || !mounted) return;
    await _ctrl.endCallForAll();
    _closeCallSurface();
  }

  Future<void> _hangUpAndClose() async {
    if (_ctrl.isRoomOwner) {
      final decision = await _showHostLeaveDialog();
      if (!mounted || decision == null) return;
      if (decision) {
        await _ctrl.endCallForAll();
      } else {
        await _ctrl.hangUp();
      }
    } else {
      await _ctrl.hangUp();
    }
    _closeCallSurface();
  }

  /// 房主挂断时弹出 Telegram 风格确认框，允许勾选「结束视频聊天」直接关闭房间。
  /// 返回 null 表示取消，false 表示仅自己退出，true 表示结束房间。
  Future<bool?> _showHostLeaveDialog() async {
    final s = widget.strings;
    var endForAll = false;
    return showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: s('liveLeaveDialogTitle'),
      barrierColor: const Color(0x88000000),
      transitionDuration: TgMotion.of(context, TgMotion.modal),
      pageBuilder: (dialogCtx, _, _) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final palette = TgTheme.of(ctx);
          final isDark = palette.brightness == Brightness.dark;
          final bg = palette.panel.surface;
          final fg = palette.primaryText;
          final sub = palette.secondaryText;
          final accent = palette.accentText;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isDark ? const Color(0x22ffffff) : palette.divider,
                      width: 0.7,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          s('liveLeaveDialogTitle'),
                          style: Tg.text(17.5, color: fg, weight: FontWeight.w600),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          s('liveLeaveDialogMessage'),
                          style: Tg.text(14, color: sub),
                        ),
                        const SizedBox(height: 16),
                        GestureDetector(
                          key: const ValueKey('live_leave_end_checkbox'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setDialogState(() => endForAll = !endForAll),
                          child: Row(
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 140),
                                width: 20,
                                height: 20,
                                decoration: BoxDecoration(
                                  color: endForAll ? accent : const Color(0x00000000),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: endForAll ? accent : sub,
                                    width: 1.8,
                                  ),
                                ),
                                child: endForAll
                                    ? const Center(
                                        child: CustomPaint(
                                          size: Size(12, 12),
                                          painter: _LeaveCheckPainter(),
                                        ),
                                      )
                                    : null,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  s('liveEndVideoChatOption'),
                                  style: Tg.text(14.5, color: fg),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TgButton(
                              key: const ValueKey('live_leave_cancel'),
                              label: s('cancel'),
                              radius: 8,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              onPressed: () => Navigator.pop(dialogCtx, null),
                              child: Text(
                                s('cancel'),
                                style: Tg.text(14, color: accent, weight: FontWeight.w600),
                              ),
                            ),
                            const SizedBox(width: 6),
                            TgButton(
                              key: const ValueKey('live_leave_confirm'),
                              label: s('liveHangUp'),
                              radius: 8,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              onPressed: () => Navigator.pop(dialogCtx, endForAll),
                              child: Text(
                                s('liveHangUp'),
                                style: Tg.text(
                                  14,
                                  color: palette.errorText,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
      transitionBuilder: (_, anim, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
        child: child,
      ),
    );
  }

  void _onMessagesPressed() {
    if (widget.detachedWindow) {
      widget.onFocusMain?.call();
      return;
    }
    LiveSessionManager.instance.onFocusMainRequested?.call(
      widget.chatId,
      widget.chatType,
    );
    if (widget.mobileSheet && widget.onMinimize != null) {
      widget.onMinimize!();
      return;
    }
    Navigator.maybePop(context);
  }

  String _formatDuration(int secs) {
    final m = secs ~/ 60;
    final s = secs % 60;
    String p2(int n) => n < 10 ? '0$n' : '$n';
    return '${p2(m)}:${p2(s)}';
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final p = TgTheme.of(context);
    const bgColor = Color(0xff131c26);
    const cardColor = Color(0xff1c2733);
    const stageColor = Color(0xff0d141c);
    final accent = p.accentText;

    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: (event) {
        if (_fullscreenParticipantId != null &&
            event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape) {
          unawaited(_exitFullscreen());
          return;
        }
        _ctrl.handleKeyEvent(event);
      },
      child: ListenableBuilder(
        listenable: _ctrl,
        builder: (context, _) {
          final isDesktopPlatform =
              Platform.isWindows || Platform.isLinux || Platform.isMacOS;
          final isMobile = !widget.detachedWindow &&
              (widget.mobileSheet || !isDesktopPlatform);
          if (_fullscreenParticipantId != null) {
            LiveParticipant? target;
            for (final vp in _ctrl.videoParticipants) {
              if (vp.id == _fullscreenParticipantId) {
                target = vp;
                break;
              }
            }
            if (target != null) {
              return LiveFullscreenVideoView(
                participant: target,
                controller: _ctrl,
                strings: s,
                accent: accent,
                onExitFullscreen: () => unawaited(_exitFullscreen()),
              );
            }
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) unawaited(_exitFullscreen());
            });
          }
          final title = _ctrl.title.isNotEmpty
              ? _ctrl.title
              : s('liveVideoChat');
          final countText = s('liveParticipantsCount').replaceFirst(
            '{count}',
            '${_ctrl.participants.length}',
          );
          final subtitle = _ctrl.kickedDuplicate ||
                  _ctrl.state == LiveConnectionState.ended
              ? s('liveDisconnected')
              : _ctrl.state == LiveConnectionState.connecting
              ? s('liveConnecting')
              : _ctrl.state == LiveConnectionState.reconnecting
              ? s('liveReconnecting')
              : _ctrl.state == LiveConnectionState.failed
              ? s('liveConnectionFailed')
              : (_ctrl.elapsedSeconds > 0
                    ? '$countText  ${_formatDuration(_ctrl.elapsedSeconds)}'
                    : countText);
          final hasStage = _ctrl.hasAnyVideoStage;

          final body = isMobile
              ? _buildMobileSheet(
                  bgColor: bgColor,
                  cardColor: cardColor,
                  stageColor: stageColor,
                  accent: accent,
                  title: title,
                  subtitle: subtitle,
                  hasStage: hasStage,
                )
              : _buildDesktopBody(
                  bgColor: bgColor,
                  cardColor: cardColor,
                  stageColor: stageColor,
                  accent: accent,
                  title: title,
                  subtitle: subtitle,
                  hasStage: hasStage,
                );
          if (!_ctrl.kickedDuplicate) return body;
          return Stack(
            fit: StackFit.expand,
            children: [
              body,
              _buildDuplicateKickOverlay(s, accent),
            ],
          );
        },
      ),
    );
  }


  /// 同账号在另一设备加入通话时，在视频通话界面内弹出不可穿透的阻塞对话框，由用户决定关闭或重新加入。
  Widget _buildDuplicateKickOverlay(Strings s, Color accent) => Positioned.fill(
    key: const ValueKey('live_duplicate_kick_overlay'),
    child: AbsorbPointer(
      absorbing: false,
      child: ColoredBox(
        color: const Color(0xb3000000),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xff1e2936),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0x26ffffff)),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x66000000),
                      blurRadius: 24,
                      offset: Offset(0, 10),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        s('liveKickedTitle'),
                        style: Tg.text(
                          17.5,
                          color: const Color(0xffffffff),
                          weight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        s('liveKickedDuplicate'),
                        style: Tg.text(14, color: const Color(0xccffffff)),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TgButton(
                            key: const ValueKey('live_kick_close_btn'),
                            label: s('close'),
                            radius: 8,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            onPressed: _ctrl.dismissAfterKick,
                            child: Text(
                              s('close'),
                              style: Tg.text(
                                14,
                                color: const Color(0xccffffff),
                                weight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          TgButton(
                            key: const ValueKey('live_kick_rejoin_btn'),
                            label: s('liveRejoin'),
                            radius: 8,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            onPressed: () => unawaited(_ctrl.rejoinAfterKick()),
                            child: Text(
                              s('liveRejoin'),
                              style: Tg.text(
                                14,
                                color: accent,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _buildDesktopBody({
    required Color bgColor,
    required Color cardColor,
    required Color stageColor,
    required Color accent,
    required String title,
    required String subtitle,
    required bool hasStage,
  }) {
    final s = widget.strings;
    return ColoredBox(
      color: bgColor,
      child: SafeArea(
        child: Column(
          children: [
            LiveDesktopTitleBar(
              title: title,
              subtitle: subtitle,
              strings: s,
              pinned: _pinned,
              showSidebarToggle: hasStage,
              sidebarOpen: _sidebarOpen,
              detachedWindow: widget.detachedWindow,
              recording: _ctrl.recording,
              onMenu: (anchor) => unawaited(_openDesktopMenu(anchor)),
              onTogglePin: _togglePin,
              onToggleSidebar: () =>
                  setState(() => _sidebarOpen = !_sidebarOpen),
              onClose: () => unawaited(_hangUpAndClose()),
            ),
            if (_ctrl.error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0x33d9534f),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: Text(
                      _ctrl.error!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Tg.text(12, color: const Color(0xffffb3b3)),
                    ),
                  ),
                ),
              ),
            Expanded(
              child: RepaintBoundary(
                key: _stageCaptureKey,
                child: hasStage
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              LiveVideoStageView(
                                controller: _ctrl,
                                strings: s,
                                darkSurface: stageColor,
                                accent: accent,
                                edgeToEdge: true,
                                onFullscreenParticipant: (vp) =>
                                    unawaited(_enterFullscreen(vp)),
                              ),
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 16,
                                child: Center(
                                  child: LiveBottomControlsBar(
                                    controller: _ctrl,
                                    strings: s,
                                    mobile: false,
                                    floatingPill: true,
                                    accent: accent,
                                    onScreenShare: () =>
                                        unawaited(_handleScreenShare()),
                                    onToggleCamera: () =>
                                        unawaited(_ctrl.toggleCamera()),
                                    onToggleSpeaker: () =>
                                        unawaited(_ctrl.toggleSpeakerphone()),
                                    onMessages: _onMessagesPressed,
                                    onHangUp: () => unawaited(_hangUpAndClose()),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        ClipRect(
                          child: AnimatedContainer(
                            key: const ValueKey('live_sidebar_anim'),
                            duration: TgMotion.of(context, TgMotion.sidebar),
                            curve: TgMotion.desktopEaseOut,
                            width: _sidebarOpen ? 280 : 0,
                            child: OverflowBox(
                              alignment: AlignmentDirectional.topStart,
                              minWidth: 280,
                              maxWidth: 280,
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(10, 6, 12, 12),
                                child: Align(
                                  alignment: Alignment.topCenter,
                                  child: LiveParticipantListCard(
                                    participants: _ctrl.participants,
                                    strings: s,
                                    cardColor: cardColor,
                                    accent: accent,
                                    connectionState: _ctrl.state,
                                    kickedDuplicate: _ctrl.kickedDuplicate,
                                    pinnedVideoParticipantId:
                                        _ctrl.pinnedVideoParticipantId,
                                    onTapParticipant: (member) =>
                                        _ctrl.togglePinVideo(member.id),
                                    onInvite: () => unawaited(_inviteUsers()),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 440),
                          child: LiveParticipantListCard(
                            participants: _ctrl.participants,
                            strings: s,
                            cardColor: cardColor,
                            accent: accent,
                            connectionState: _ctrl.state,
                            kickedDuplicate: _ctrl.kickedDuplicate,
                            pinnedVideoParticipantId:
                                _ctrl.pinnedVideoParticipantId,
                            onTapParticipant: (member) =>
                                _ctrl.togglePinVideo(member.id),
                            onInvite: () => unawaited(_inviteUsers()),
                          ),
                        ),
                      ),
                    ),
              ),
            ),
            if (!hasStage)
              LiveBottomControlsBar(
                controller: _ctrl,
                strings: s,
                mobile: false,
                accent: accent,
                onScreenShare: () => unawaited(_handleScreenShare()),
                onToggleCamera: () => unawaited(_ctrl.toggleCamera()),
                onToggleSpeaker: () => unawaited(_ctrl.toggleSpeakerphone()),
                onMessages: _onMessagesPressed,
                onHangUp: () => unawaited(_hangUpAndClose()),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileSheet({
    required Color bgColor,
    required Color cardColor,
    required Color stageColor,
    required Color accent,
    required String title,
    required String subtitle,
    required bool hasStage,
  }) {
    final s = widget.strings;
    return ColoredBox(
      color: bgColor,
      child: SafeArea(
        top: !widget.mobileSheet,
        child: Column(
          children: [
            if (widget.mobileSheet && widget.mobileSheetTopInset > 0)
              SizedBox(height: widget.mobileSheetTopInset),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragUpdate: widget.mobileSheet
                  ? (d) {
                      if (widget.onMobileSheetDragUpdate != null) {
                        widget.onMobileSheetDragUpdate!(d.delta.dy);
                      } else if (d.delta.dy > 0) {
                        _sheetDragOffset += d.delta.dy;
                      }
                    }
                  : null,
              onVerticalDragEnd: widget.mobileSheet
                  ? (d) {
                      if (widget.onMobileSheetDragEnd != null) {
                        widget.onMobileSheetDragEnd!(d.primaryVelocity ?? 0);
                      } else if (_sheetDragOffset > 96 ||
                          (d.primaryVelocity != null &&
                              d.primaryVelocity! > 500)) {
                        _sheetDragOffset = 0;
                        widget.onMinimize?.call();
                      } else {
                        _sheetDragOffset = 0;
                      }
                    }
                  : null,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 4),
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0x38ffffff),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onPanStart: Platform.isWindows
                    ? (_) => startDesktopWindowDrag()
                    : null,
                onDoubleTap: Platform.isWindows
                    ? toggleDesktopWindowMaximize
                    : null,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 6, 10, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Tg.text(
                                    20,
                                    color: const Color(0xffffffff),
                                    weight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (_ctrl.recording) ...[
                                const SizedBox(width: 8),
                                const LiveRecordingDot(size: 9),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Tg.text(12.5, color: const Color(0x99ffffff)),
                          ),
                        ],
                      ),
                    ),
                    Builder(
                      builder: (btnCtx) => TgButton(
                        key: const ValueKey('live_mobile_menu_btn'),
                        label: s('more'),
                        radius: 18,
                        padding: const EdgeInsets.all(8),
                        onPressed: () => unawaited(_openMobileMenu(btnCtx)),
                        child: const SizedBox(
                          width: 20,
                          height: 20,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _Dot(),
                              SizedBox(height: 3),
                              _Dot(),
                              SizedBox(height: 3),
                              _Dot(),
                            ],
                          ),
                        ),
                      ),
                    ),
                    ],
                  ),
                ),
              ),
                ],
              ),
            ),
              Expanded(
                child: RepaintBoundary(
                  key: _stageCaptureKey,
                  child: Column(
                    children: [
                      if (hasStage)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                          child: SizedBox(
                            height: 220,
                            child: LiveVideoStageView(
                              controller: _ctrl,
                              strings: s,
                              darkSurface: stageColor,
                              accent: accent,
                              compact: true,
                              onFullscreenParticipant: (vp) =>
                                  unawaited(_enterFullscreen(vp)),
                            ),
                          ),
                        ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: LiveParticipantListCard(
                              participants: _ctrl.participants,
                              strings: s,
                              cardColor: cardColor,
                              accent: accent,
                              connectionState: _ctrl.state,
                              kickedDuplicate: _ctrl.kickedDuplicate,
                              mobile: true,
                              pinnedVideoParticipantId:
                                  _ctrl.pinnedVideoParticipantId,
                              onTapParticipant: (member) =>
                                  _ctrl.togglePinVideo(member.id),
                              onInvite: () => unawaited(_inviteUsers()),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              LiveBottomControlsBar(
                controller: _ctrl,
                strings: s,
                mobile: true,
                accent: accent,
                onScreenShare: () => unawaited(_handleScreenShare()),
                onToggleCamera: () => unawaited(_ctrl.toggleCamera()),
                onToggleSpeaker: () => unawaited(_ctrl.toggleSpeakerphone()),
                onMessages: _onMessagesPressed,
                onHangUp: () => unawaited(_hangUpAndClose()),
              ),
            ],
          ),
        ),
      );
  }
}

class _Dot extends StatelessWidget {
  const _Dot();
  @override
  Widget build(BuildContext context) => Container(
    width: 3.6,
    height: 3.6,
    decoration: const BoxDecoration(
      color: Color(0xccffffff),
      shape: BoxShape.circle,
    ),
  );
}

class _LeaveCheckPainter extends CustomPainter {
  const _LeaveCheckPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xffffffff)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true;
    final path = Path()
      ..moveTo(size.width * 0.16, size.height * 0.52)
      ..lineTo(size.width * 0.42, size.height * 0.78)
      ..lineTo(size.width * 0.86, size.height * 0.24);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}


/// 支持自由拖动高度的移动端视频通话抽屉：可贴顶全屏展开、任意高度悬停，或下拉隐藏最小化。
class _DraggableMobileLiveSheet extends StatefulWidget {
  const _DraggableMobileLiveSheet({
    required this.controller,
    required this.strings,
    required this.onDismiss,
  });

  final LiveCallController controller;
  final Strings strings;
  final VoidCallback onDismiss;

  @override
  State<_DraggableMobileLiveSheet> createState() =>
      _DraggableMobileLiveSheetState();
}

class _DraggableMobileLiveSheetState extends State<_DraggableMobileLiveSheet> {
  double _heightFactor = 0.86;
  bool _dragging = false;

  void _onDragUpdate(double dy, double screenHeight) {
    if (screenHeight <= 0) return;
    setState(() {
      _dragging = true;
      _heightFactor = (_heightFactor - dy / screenHeight).clamp(0.28, 1.0);
    });
  }

  void _onDragEnd(double velocity) {
    if (velocity > 420 || _heightFactor < 0.44) {
      widget.onDismiss();
      return;
    }
    setState(() {
      _dragging = false;
      if (velocity < -420 || _heightFactor > 0.94) {
        _heightFactor = 1.0;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final screenH = mq.size.height;
    final topPad = mq.padding.top;
    final fullBlend = ((_heightFactor - 0.92) / 0.08).clamp(0.0, 1.0);
    final radius = 20.0 * (1.0 - fullBlend);
    final inset = topPad * fullBlend;
    return Align(
      alignment: Alignment.bottomCenter,
      child: AnimatedContainer(
        duration: _dragging ? Duration.zero : const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        width: mq.size.width,
        height: screenH * _heightFactor,
        child: ClipRRect(
          borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
          child: LiveCallPage(
            client: widget.controller.client,
            strings: widget.strings,
            chatId: widget.controller.chatId,
            chatType: widget.controller.chatType,
            initialTitle: widget.controller.title,
            selfId: widget.controller.selfId,
            selfName: widget.controller.selfName,
            selfAvatar: widget.controller.selfAvatar,
            initialRoomId: widget.controller.roomId,
            externalController: widget.controller,
            mobileSheet: true,
            mobileSheetTopInset: inset,
            onMobileSheetDragUpdate: (dy) => _onDragUpdate(dy, screenH),
            onMobileSheetDragEnd: _onDragEnd,
            onMinimize: widget.onDismiss,
          ),
        ),
      ),
    );
  }
}
