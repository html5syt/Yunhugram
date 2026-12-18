import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/theme/theme.dart';
import '../../ui/theme/window_chrome.dart';
import 'live_controller.dart';
import 'live_icons.dart';

/// 对照 Telegram Desktop `image-3.png` / `image-4.png` 的独立通话窗口顶栏：
/// 左侧 `⋮` 菜单，中间标题与人数/时长，右侧成员侧栏切换、窗口置顶（Pin）与标准窗口控制按钮。
class LiveDesktopTitleBar extends StatelessWidget {
  const LiveDesktopTitleBar({
    required this.title,
    required this.subtitle,
    required this.strings,
    required this.pinned,
    required this.showSidebarToggle,
    required this.sidebarOpen,
    required this.detachedWindow,
    required this.onMenu,
    required this.onTogglePin,
    required this.onToggleSidebar,
    required this.onClose,
    super.key,
  });

  final String title;
  final String subtitle;
  final Strings strings;
  final bool pinned;
  final bool showSidebarToggle;
  final bool sidebarOpen;
  final bool detachedWindow;
  final ValueChanged<BuildContext> onMenu;
  final VoidCallback onTogglePin;
  final VoidCallback onToggleSidebar;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final s = strings;
    return SizedBox(
      height: 52,
      child: Row(
        children: [
          const SizedBox(width: 8),
          Builder(
            builder: (btnCtx) => TgButton(
              key: const ValueKey('live_top_menu'),
              label: s('more'),
              radius: 18,
              padding: const EdgeInsets.all(8),
              onPressed: () => onMenu(btnCtx),
              child: const _VerticalDotsIcon(color: Color(0xccffffff)),
            ),
          ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: detachedWindow
                  ? (_) => startDesktopWindowDrag()
                  : null,
              onDoubleTap: detachedWindow
                  ? () => toggleDesktopWindowMaximize()
                  : null,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tg.text(
                      15,
                      color: const Color(0xffffffff),
                      weight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tg.text(12, color: const Color(0x99ffffff)),
                  ),
                ],
              ),
            ),
          ),
          if (showSidebarToggle)
            TgButton(
              key: const ValueKey('live_sidebar_toggle'),
              label: s('liveToggleSidebar'),
              radius: 16,
              padding: const EdgeInsets.all(7),
              onPressed: onToggleSidebar,
              child: LiveVectorIcon(
                LiveVectorIconKind.sidebarToggle,
                size: 18,
                color: sidebarOpen
                    ? const Color(0xffffffff)
                    : const Color(0x88ffffff),
                filled: sidebarOpen,
              ),
            ),
          if (detachedWindow) ...[
            TgButton(
              key: const ValueKey('live_pin_window'),
              label: s(pinned ? 'liveUnpinWindow' : 'livePinWindow'),
              radius: 16,
              padding: const EdgeInsets.all(7),
              onPressed: onTogglePin,
              child: LiveVectorIcon(
                LiveVectorIconKind.pinWindow,
                size: 17,
                color: pinned
                    ? const Color(0xff58b4ff)
                    : const Color(0xbbffffff),
                filled: pinned,
              ),
            ),
            _WinCaptionButton(
              key: const ValueKey('live_win_min'),
              label: s('minimize'),
              onTap: minimizeDesktopWindow,
              kind: _WinBtnKind.minimize,
            ),
            _WinCaptionButton(
              key: const ValueKey('live_win_max'),
              label: s('maximize'),
              onTap: toggleDesktopWindowMaximize,
              kind: _WinBtnKind.maximize,
            ),
            _WinCaptionButton(
              key: const ValueKey('live_win_close'),
              label: s('close'),
              onTap: onClose,
              kind: _WinBtnKind.close,
            ),
          ] else
            const SizedBox(width: 8),
        ],
      ),
    );
  }
}

enum _WinBtnKind { minimize, maximize, close }

class _WinCaptionButton extends StatefulWidget {
  const _WinCaptionButton({
    required this.label,
    required this.onTap,
    required this.kind,
    super.key,
  });

  final String label;
  final VoidCallback onTap;
  final _WinBtnKind kind;

  @override
  State<_WinCaptionButton> createState() => _WinCaptionButtonState();
}

class _WinCaptionButtonState extends State<_WinCaptionButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bg = _hovered
        ? (widget.kind == _WinBtnKind.close
              ? const Color(0xffe81123)
              : const Color(0x1fffffff))
        : const Color(0x00000000);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Semantics(
          button: true,
          label: widget.label,
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Center(
              child: CustomPaint(
                size: const Size.square(12),
                painter: _WinBtnPainter(widget.kind),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WinBtnPainter extends CustomPainter {
  const _WinBtnPainter(this.kind);
  final _WinBtnKind kind;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xd9ffffff)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round;
    final w = size.width;
    final h = size.height;
    switch (kind) {
      case _WinBtnKind.minimize:
        canvas.drawLine(Offset(1, h * 0.55), Offset(w - 1, h * 0.55), p);
      case _WinBtnKind.maximize:
        canvas.drawRect(Rect.fromLTWH(1.5, 1.5, w - 3, h - 3), p);
      case _WinBtnKind.close:
        canvas.drawLine(Offset(1.5, 1.5), Offset(w - 1.5, h - 1.5), p);
        canvas.drawLine(Offset(w - 1.5, 1.5), Offset(1.5, h - 1.5), p);
    }
  }

  @override
  bool shouldRepaint(_WinBtnPainter old) => old.kind != kind;
}

class _VerticalDotsIcon extends StatelessWidget {
  const _VerticalDotsIcon({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 20,
    height: 20,
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < 3; i++) ...[
          if (i > 0) const SizedBox(height: 3),
          Container(
            width: 3.4,
            height: 3.4,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
        ],
      ],
    ),
  );
}

/// 底部 5 键控制栏：
/// 桌面端：`屏幕` / `视频` / 居中话筒 / `消息` / `挂断`（对齐 `image-3.png`、`image-9.png`）
/// 移动端：`扬声器` / `相机` / 居中话筒 / `消息` / `挂断`（对齐 `image-12.jpg`）
class LiveBottomControlsBar extends StatelessWidget {
  const LiveBottomControlsBar({
    required this.controller,
    required this.strings,
    required this.mobile,
    required this.accent,
    required this.onScreenShare,
    required this.onToggleCamera,
    required this.onToggleSpeaker,
    required this.onMessages,
    required this.onHangUp,
    super.key,
  });

  final LiveCallController controller;
  final Strings strings;
  final bool mobile;
  final Color accent;
  final VoidCallback onScreenShare;
  final VoidCallback onToggleCamera;
  final VoidCallback onToggleSpeaker;
  final VoidCallback onMessages;
  final VoidCallback onHangUp;

  @override
  Widget build(BuildContext context) {
    final s = strings;
    final connecting = controller.state == LiveConnectionState.connecting;
    final muted = controller.muted;
    final micBg = connecting
        ? const Color(0x33ffffff)
        : (muted
              ? (mobile ? const Color(0xff5ba7e6) : const Color(0x2effffff))
              : const Color(0xff3bc471));
    final micLabel = connecting
        ? s('liveConnecting')
        : (muted
              ? s(mobile ? 'liveUnmute' : 'liveMuted')
              : s('liveSpeaking'));

    final screenDisabled = !controller.canEnableScreenShare && !controller.screenOn;
    final cameraDisabled = !controller.canEnableCamera && !controller.cameraOn;

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 10, 12, mobile ? 14 : 18),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (mobile)
            _RoundActionButton(
              key: const ValueKey('live_btn_speaker'),
              icon: controller.settings.speakerphoneOn
                  ? LiveVectorIconKind.speakerOn
                  : LiveVectorIconKind.speakerOff,
              label: s(
                controller.settings.speakerphoneOn
                    ? 'liveSpeaker'
                    : 'liveEarpiece',
              ),
              bg: controller.settings.speakerphoneOn
                  ? const Color(0xff5ba7e6)
                  : const Color(0x2effffff),
              onTap: onToggleSpeaker,
            )
          else
            _RoundActionButton(
              key: const ValueKey('live_btn_screen'),
              icon: LiveVectorIconKind.screenShare,
              label: s('liveScreen'),
              bg: controller.screenOn
                  ? accent
                  : const Color(0x26ffffff),
              disabled: screenDisabled,
              onTap: onScreenShare,
            ),
          _RoundActionButton(
            key: const ValueKey('live_btn_camera'),
            icon: controller.cameraOn
                ? LiveVectorIconKind.videoCamera
                : LiveVectorIconKind.videoCameraOff,
            label: s(mobile ? 'liveCamera' : 'liveVideo'),
            bg: controller.cameraOn
                ? accent
                : (mobile ? const Color(0xff235275) : const Color(0x26ffffff)),
            disabled: cameraDisabled,
            onTap: onToggleCamera,
          ),
          _CenterMicButton(
            key: const ValueKey('live_btn_mic'),
            muted: muted,
            connecting: connecting,
            audioLevel: controller.audioLevel,
            bg: micBg,
            accent: accent,
            label: micLabel,
            onTap: () => unawaited(controller.toggleMute()),
          ),
          _RoundActionButton(
            key: const ValueKey('live_btn_messages'),
            icon: LiveVectorIconKind.chatBubble,
            label: s('liveMessages'),
            bg: mobile ? const Color(0xff235275) : const Color(0x26ffffff),
            onTap: onMessages,
          ),
          _RoundActionButton(
            key: const ValueKey('live_btn_hangup'),
            icon: LiveVectorIconKind.hangUp,
            label: s('liveHangUp'),
            bg: const Color(0xff9c3439),
            onTap: onHangUp,
          ),
        ],
      ),
    );
  }
}

class _RoundActionButton extends StatelessWidget {
  const _RoundActionButton({
    required this.icon,
    required this.label,
    required this.bg,
    required this.onTap,
    this.disabled = false,
    super.key,
  });

  final LiveVectorIconKind icon;
  final String label;
  final Color bg;
  final VoidCallback onTap;
  final bool disabled;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: disabled ? 0.42 : 1.0,
    child: SizedBox(
      width: 62,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TgButton(
            label: label,
            radius: 26,
            padding: EdgeInsets.zero,
            onPressed: onTap,
            child: Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
              child: Center(
                child: LiveVectorIcon(
                  icon,
                  size: 22,
                  color: const Color(0xffffffff),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: Tg.text(11.5, color: const Color(0xccffffff)),
          ),
        ],
      ),
    ),
  );
}

class _CenterMicButton extends StatelessWidget {
  const _CenterMicButton({
    required this.muted,
    required this.connecting,
    required this.audioLevel,
    required this.bg,
    required this.accent,
    required this.label,
    required this.onTap,
    super.key,
  });

  final bool muted;
  final bool connecting;
  final double audioLevel;
  final Color bg;
  final Color accent;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final glowScale = muted ? 0.0 : audioLevel.clamp(0.0, 1.0);
    return SizedBox(
      width: 74,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TgButton(
            label: label,
            radius: 30,
            padding: EdgeInsets.zero,
            onPressed: onTap,
            child: SizedBox(
              width: 58,
              height: 58,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (glowScale > 0.02)
                    Container(
                      width: 52 + glowScale * 14,
                      height: 52 + glowScale * 14,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xff3bc471)
                            .withValues(alpha: 0.25 + glowScale * 0.25),
                      ),
                    ),
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: bg,
                      shape: BoxShape.circle,
                      border: connecting
                          ? Border.all(
                              color: accent,
                              width: 2.5,
                            )
                          : null,
                    ),
                    child: Center(
                      child: LiveVectorIcon(
                        muted
                            ? LiveVectorIconKind.micOff
                            : LiveVectorIconKind.micOn,
                        size: 24,
                        color: const Color(0xffffffff),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: Tg.text(11.5, color: const Color(0xddffffff)),
          ),
        ],
      ),
    );
  }
}

/// 移动端通话右上角 `⋮` 弹出菜单（对照 Telegram Android `image-12.jpg`）：
/// 包含音频、噪音抑制（含副标题状态）、修改标题、分享屏幕、开始录制、以其他方式直播、结束视频聊天。
Future<String?> showMobileLiveMenu({
  required BuildContext context,
  required LiveCallController controller,
  required Strings strings,
}) => showGeneralDialog<String>(
  context: context,
  barrierDismissible: true,
  barrierLabel: strings('more'),
  barrierColor: const Color(0x55000000),
  transitionDuration: const Duration(milliseconds: 160),
  pageBuilder: (dialogCtx, _, _) {
    final s = strings;
    final audioSub = controller.settings.speakerphoneOn
        ? s('liveSpeaker')
        : s('liveEarpiece');
    final nsSub = controller.settings.noiseSuppression
        ? s('liveEnabled')
        : s('liveDisabled');
    return SafeArea(
      child: Align(
        alignment: Alignment.topRight,
        child: Padding(
          padding: const EdgeInsets.only(top: 56, right: 14),
          child: SizedBox(
            width: math.min(252, MediaQuery.sizeOf(dialogCtx).width - 28),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xff1e2733),
                borderRadius: BorderRadius.circular(14),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x66000000),
                    blurRadius: 18,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _MobileMenuRow(
                      icon: LiveVectorIconKind.speakerOn,
                      title: s('liveAudio'),
                      subtitle: audioSub,
                      onTap: () => Navigator.pop(dialogCtx, 'audio'),
                    ),
                    _MobileMenuRow(
                      icon: LiveVectorIconKind.noiseSuppression,
                      title: s('liveNoiseSuppressionShort'),
                      subtitle: nsSub,
                      onTap: () => Navigator.pop(dialogCtx, 'noise'),
                    ),
                    Container(
                      height: 0.5,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: const Color(0x1fffffff),
                    ),
                    _MobileMenuRow(
                      icon: LiveVectorIconKind.chatBubble,
                      title: s('liveEditTitle'),
                      onTap: () => Navigator.pop(dialogCtx, 'title'),
                    ),
                    _MobileMenuRow(
                      icon: LiveVectorIconKind.screenShare,
                      title: s('liveShareScreen'),
                      onTap: () => Navigator.pop(dialogCtx, 'screen'),
                    ),
                    _MobileMenuRow(
                      icon: LiveVectorIconKind.videoCamera,
                      title: s(
                        controller.recording
                            ? 'liveStopRecordingVideo'
                            : 'liveStartRecordingVideo',
                      ),
                      onTap: () => Navigator.pop(dialogCtx, 'record'),
                    ),
                    _MobileMenuRow(
                      icon: LiveVectorIconKind.videoCamera,
                      title: s('liveStreamOtherApps'),
                      onTap: () => Navigator.pop(dialogCtx, 'rtmp'),
                    ),
                    _MobileMenuRow(
                      icon: LiveVectorIconKind.hangUp,
                      title: s('liveEndVideoChat'),
                      destructive: true,
                      onTap: () => Navigator.pop(dialogCtx, 'end'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  },
  transitionBuilder: (_, anim, _, child) => FadeTransition(
    opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
    child: ScaleTransition(
      alignment: Alignment.topRight,
      scale: Tween<double>(begin: 0.92, end: 1.0).animate(
        CurvedAnimation(parent: anim, curve: Curves.easeOutCubic),
      ),
      child: child,
    ),
  ),
);

class _MobileMenuRow extends StatelessWidget {
  const _MobileMenuRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.destructive = false,
  });

  final LiveVectorIconKind icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final fg = destructive
        ? const Color(0xffe56b6f)
        : const Color(0xffffffff);
    return TgButton(
      label: title,
      radius: 8,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      onPressed: onTap,
      child: Row(
        children: [
          LiveVectorIcon(icon, size: 20, color: fg),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Tg.text(14.5, color: fg),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tg.text(12, color: const Color(0x99ffffff)),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
