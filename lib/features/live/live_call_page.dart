import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/controls/menu.dart';
import '../../ui/dialogs.dart';
import '../../ui/page_route.dart';
import '../../ui/platform.dart';
import '../../ui/theme/theme.dart';
import 'live_controller.dart';
import 'live_invite_dialog.dart';
import 'live_rtmp_dialog.dart';
import 'live_settings_dialog.dart';

/// 打开 Telegram 风格音视频通话界面（横屏还原 `image-6.png`，竖屏自适应移动端布局）。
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
  String initialRoomId = '',
  List<String> inviteUserIds = const [],
}) => pushTgPage<void>(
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

  @override
  State<LiveCallPage> createState() => _LiveCallPageState();
}

class _LiveCallPageState extends State<LiveCallPage> {
  late final LiveCallController _ctrl;
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _ctrl = LiveCallController(
      client: widget.client,
      chatId: widget.chatId,
      chatType: widget.chatType,
      initialTitle: widget.initialTitle,
      selfId: widget.selfId,
      selfName: widget.selfName,
      selfAvatar: widget.selfAvatar,
      initialRoomId: widget.initialRoomId,
    );
    unawaited(
      _ctrl.startOrJoin(
        inviteUserIds: widget.inviteUserIds,
        customTitle: widget.initialTitle,
      ),
    );
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _openTopMenu(BuildContext anchor) async {
    final s = widget.strings;
    // 对照 image-6.png + prompt-live.md #3.3 & #4：
    // 已移除“将我显示为...”，并将“以其他方式直播...”移至此处菜单。
    final action = await showTgMenu(
      anchor,
      [
        TgMenuItem('title', s('liveEditTitle'), 'msg_edit'),
        TgMenuItem(
          'record',
          s(_ctrl.recording ? 'liveStopRecording' : 'liveStartRecording'),
          'input_mic',
        ),
        TgMenuItem('rtmp', s('liveStreamOtherApps'), 'msg_video'),
        TgMenuItem('settings', s('liveSettings'), 'msg_settings'),
        TgMenuItem('end', s('liveEndVideoChat'), 'msg_delete', destructive: true),
      ],
      label: s('more'),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'title':
        await _editTitleDialog();
      case 'record':
        _ctrl.toggleRecording();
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
          onEndCall: _confirmAndEndCall,
        );
      case 'end':
        await _confirmAndEndCall();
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
    if (mounted) Navigator.maybePop(context);
  }

  Future<void> _hangUpAndClose() async {
    await _ctrl.hangUp();
    if (mounted) Navigator.maybePop(context);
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
    final desktop = tgIsDesktopLayout(context);
    const bg = Color(0xff0e1621);
    const cardBg = Color(0xff17212b);
    const primary = Color(0xfff1f5f9);
    const muted = Color(0xff7d90a5);
    const accent = Color(0xff4da6ff);
    const danger = Color(0xffd94646);

    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _ctrl.handleKeyEvent,
      child: AnnotatedRegion(
        value: TgTheme.barsOn(bg),
        child: ColoredBox(
          color: bg,
          child: SafeArea(
            child: AnimatedBuilder(
              animation: _ctrl,
              builder: (_, _) {
                final countLabel = s('liveParticipantsCount').replaceFirst(
                  '{count}',
                  '${_ctrl.participants.length}',
                );
                final subText = _ctrl.state == LiveConnectionState.connecting
                    ? s('liveConnecting')
                    : _ctrl.recording
                    ? '$countLabel  ${s('liveRecordingActive')} ${_formatDuration(_ctrl.elapsedSeconds)}'
                    : '$countLabel  ${_formatDuration(_ctrl.elapsedSeconds)}';

                final showVideoStage =
                    _ctrl.cameraOn || _ctrl.screenOn || _ctrl.rtmpStreamReadyMuted;

                return Column(
                  children: [
                    SizedBox(
                      height: 54,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Row(
                          children: [
                            if (desktop)
                              Builder(
                                builder: (btnCtx) => TgButton(
                                  key: const ValueKey('live_top_menu'),
                                  label: s('more'),
                                  radius: 18,
                                  padding: const EdgeInsets.all(8),
                                  onPressed: () => _openTopMenu(btnCtx),
                                  child: const TgIcon(
                                    'ic_ab_other',
                                    size: 20,
                                    color: muted,
                                  ),
                                ),
                              )
                            else
                              TgButton(
                                label: s('back'),
                                radius: 18,
                                padding: const EdgeInsets.all(8),
                                onPressed: _hangUpAndClose,
                                child: const TgIcon(
                                  'ic_ab_back',
                                  size: 20,
                                  color: primary,
                                ),
                              ),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    _ctrl.title.isNotEmpty
                                        ? _ctrl.title
                                        : s('liveVideoChat'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Tg.text(
                                      15.5,
                                      color: primary,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 1),
                                  Text(
                                    subText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Tg.text(
                                      12,
                                      color: _ctrl.recording ? danger : muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (!desktop)
                              Builder(
                                builder: (btnCtx) => TgButton(
                                  key: const ValueKey('live_top_menu'),
                                  label: s('more'),
                                  radius: 18,
                                  padding: const EdgeInsets.all(8),
                                  onPressed: () => _openTopMenu(btnCtx),
                                  child: const TgIcon(
                                    'ic_ab_other',
                                    size: 20,
                                    color: primary,
                                  ),
                                ),
                              )
                            else
                              const SizedBox(width: 36),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.symmetric(
                          horizontal: desktop ? 24 : 14,
                          vertical: 10,
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: desktop ? 540 : double.infinity,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (showVideoStage) ...[
                                  _buildVideoStage(s, cardBg, primary, muted, accent),
                                  const SizedBox(height: 14),
                                ],
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: ColoredBox(
                                    color: cardBg,
                                    child: Column(
                                      children: [
                                        for (final p in _ctrl.participants)
                                          Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 11,
                                            ),
                                            child: Row(
                                              children: [
                                                TgAvatar(
                                                  id: p.id,
                                                  name: p.name,
                                                  url: p.avatar,
                                                  size: 42,
                                                ),
                                                const SizedBox(width: 12),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment.start,
                                                    children: [
                                                      Text(
                                                        p.name,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: Tg.text(
                                                          14.5,
                                                          color: primary,
                                                          weight:
                                                              FontWeight.w600,
                                                        ),
                                                      ),
                                                      const SizedBox(height: 2),
                                                      Text(
                                                        p.speaking
                                                            ? s('liveSpeaking')
                                                            : p.muted
                                                            ? s('liveListening')
                                                            : s('liveSpeaking'),
                                                        style: Tg.text(
                                                          12.5,
                                                          color: p.speaking
                                                              ? const Color(
                                                                  0xff4cd97b,
                                                                )
                                                              : accent,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                TgIcon(
                                                  'input_mic',
                                                  size: 20,
                                                  color: p.muted
                                                      ? muted
                                                      : const Color(0xff4cd97b),
                                                ),
                                              ],
                                            ),
                                          ),
                                        const ColoredBox(
                                          color: Color(0xff101923),
                                          child: SizedBox(
                                            height: 0.7,
                                            width: double.infinity,
                                          ),
                                        ),
                                        TgButton(
                                          key: const ValueKey(
                                            'live_invite_row',
                                          ),
                                          label: s('liveInviteUsers'),
                                          radius: 0,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 13,
                                          ),
                                          onPressed: _inviteUsers,
                                          child: Row(
                                            children: [
                                              const SizedBox(width: 6),
                                              const TgIcon(
                                                'msg_contact_add',
                                                size: 21,
                                                color: muted,
                                              ),
                                              const SizedBox(width: 18),
                                              Text(
                                                s('liveInviteUsers'),
                                                style: Tg.text(
                                                  14.5,
                                                  color: primary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _CallDockButton(
                            key: const ValueKey('live_btn_screen'),
                            icon: 'msg_gallery',
                            label: s('liveScreen'),
                            active: _ctrl.screenOn,
                            onTap: _ctrl.toggleScreenShare,
                          ),
                          SizedBox(width: desktop ? 24 : 18),
                          _CallDockButton(
                            key: const ValueKey('live_btn_video'),
                            icon: 'msg_video',
                            label: s('liveVideo'),
                            active: _ctrl.cameraOn,
                            onTap: () => unawaited(_ctrl.toggleCamera()),
                          ),
                          SizedBox(width: desktop ? 24 : 18),
                          _CallDockButton(
                            key: const ValueKey('live_btn_mic'),
                            icon: 'input_mic',
                            label: _ctrl.state == LiveConnectionState.connecting
                                ? s('liveConnecting')
                                : _ctrl.settings.pushToTalk
                                ? s('liveHoldToTalk')
                                : _ctrl.muted
                                ? s('liveMuted')
                                : s('liveSpeaking'),
                            active: !_ctrl.muted,
                            large: true,
                            activeColor: const Color(0xff2aa85e),
                            onTap: _ctrl.toggleMute,
                          ),
                          SizedBox(width: desktop ? 24 : 18),
                          _CallDockButton(
                            key: const ValueKey('live_btn_hangup'),
                            icon: 'miniplayer_close',
                            label: s('liveHangUp'),
                            active: true,
                            activeColor: danger,
                            onTap: _hangUpAndClose,
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVideoStage(
    Strings s,
    Color cardBg,
    Color primary,
    Color muted,
    Color accent,
  ) {
    final cam = _ctrl.winCamera;
    final rtmpRoom = _ctrl.currentRtmpRoom;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: cardBg,
            border: Border.all(
              color: _ctrl.rtmpCameraFeedActive
                  ? const Color(0xff4cd97b)
                  : const Color(0x22ffffff),
              width: _ctrl.rtmpCameraFeedActive ? 1.5 : 0.8,
            ),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_ctrl.rtmpCameraFeedActive)
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const TgIcon(
                        'msg_video',
                        size: 40,
                        color: Color(0xff4cd97b),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        s('liveRtmpCameraActive'),
                        style: Tg.text(
                          15,
                          color: primary,
                          weight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [
                          if ((rtmpRoom?.codec ?? '').isNotEmpty)
                            rtmpRoom!.codec,
                          if ((rtmpRoom?.width ?? 0) > 0)
                            '${rtmpRoom!.width}x${rtmpRoom.height}',
                          if ((rtmpRoom?.fps ?? 0) > 0)
                            '${rtmpRoom!.fps.toStringAsFixed(0)}fps',
                          if ((rtmpRoom?.bitrateKbps ?? 0) > 0)
                            '${rtmpRoom!.bitrateKbps} kbps',
                          '${rtmpRoom?.videoFrames ?? 0} frames',
                        ].join('  '),
                        style: Tg.text(12.5, color: muted),
                      ),
                    ],
                  ),
                )
              else if (_ctrl.cameraOn && cam != null)
                FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox(
                    width: cam.width.toDouble(),
                    height: cam.height.toDouble(),
                    child: Texture(textureId: cam.textureId),
                  ),
                )
              else if (_ctrl.rtmpStreamReadyMuted)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      s('liveRtmpCameraMuted'),
                      textAlign: TextAlign.center,
                      style: Tg.text(13.5, color: accent),
                    ),
                  ),
                )
              else
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TgIcon(
                        _ctrl.screenOn ? 'msg_gallery' : 'msg_video',
                        size: 36,
                        color: accent,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _ctrl.screenOn ? s('liveScreen') : s('liveVideo'),
                        style: Tg.text(14, color: primary),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CallDockButton extends StatelessWidget {
  const _CallDockButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.large = false,
    this.activeColor = const Color(0xff2b93e6),
    super.key,
  });

  final String icon, label;
  final bool active, large;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dim = large ? 58.0 : 50.0;
    final fill = active ? activeColor : const Color(0xff253341);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
          child: TgButton(
            label: label,
            radius: dim / 2,
            padding: EdgeInsets.zero,
            onPressed: onTap,
            child: SizedBox.square(
              dimension: dim,
              child: Center(
                child: TgIcon(
                  icon,
                  size: math.min(24, dim * 0.44),
                  color: const Color(0xffffffff),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: Tg.text(12, color: const Color(0xffb5c4d4)),
        ),
      ],
    );
  }
}
