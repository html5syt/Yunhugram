import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/theme/theme.dart';
import 'live_controller.dart';
import 'live_icons.dart';
import 'live_session_manager.dart';

/// 对照 Telegram Desktop `image-9.png`：主窗口顶部的全局活跃通话横幅（点击置前独立通话窗口）。
class DesktopActiveCallBar extends StatelessWidget {
  const DesktopActiveCallBar({required this.strings, super.key});

  static const double height = 36;
  final Strings strings;

  @override
  Widget build(BuildContext context) {
    final mgr = LiveSessionManager.instance;
    return ListenableBuilder(
      listenable: mgr,
      builder: (context, _) {
        if (!mgr.hasActiveCall || !mgr.isDetachedDesktop) {
          return const SizedBox.shrink();
        }
        final p = TgTheme.of(context);
        final s = strings;
        final isDark = p.brightness == Brightness.dark;
        final bg = isDark ? const Color(0xff1d2834) : p.panel.surface;
        final fg = isDark ? const Color(0xffffffff) : p.primaryText;
        final borderCol = p.divider;
        final title = switch (mgr.connectionState) {
          LiveConnectionState.connecting => s('liveConnecting'),
          LiveConnectionState.reconnecting => s('liveReconnecting'),
          LiveConnectionState.failed => s('liveConnectionFailed'),
          LiveConnectionState.ended => s('liveDisconnected'),
          LiveConnectionState.connected =>
            mgr.title.isNotEmpty ? mgr.title : s('liveVideoChat'),
        };

        return DecoratedBox(
          key: const ValueKey('desktop_active_call_bar'),
          decoration: BoxDecoration(
            color: bg,
            border: Border(
              bottom: BorderSide(
                color: borderCol,
                width: 0.6,
              ),
            ),
          ),
          child: SizedBox(
            height: height,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  TgButton(
                    key: const ValueKey('desktop_active_bar_mute'),
                    label: s(mgr.muted ? 'liveUnmute' : 'liveMute'),
                    radius: 14,
                    padding: const EdgeInsets.all(6),
                    onPressed: () => unawaited(mgr.toggleMuteActive()),
                    child: LiveVectorIcon(
                      mgr.muted
                          ? LiveVectorIconKind.micOff
                          : LiveVectorIconKind.micOn,
                      size: 18,
                      color: fg,
                    ),
                  ),
                  const SizedBox(width: 6),
                  TgAvatar(
                    id: mgr.chatId,
                    name: mgr.title,
                    url: mgr.avatarUrl,
                    size: 24,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: mgr.focusDetachedWindow,
                      child: Center(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tg.text(
                            13.5,
                            color: fg,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  TgButton(
                    key: const ValueKey('desktop_active_bar_hangup'),
                    label: s('liveHangUp'),
                    radius: 14,
                    padding: const EdgeInsets.all(6),
                    onPressed: () => unawaited(mgr.hangUpActive()),
                    child: LiveVectorIcon(
                      LiveVectorIconKind.hangUp,
                      size: 19,
                      color: p.errorText,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 对照 Telegram Android `image-11.jpg`：竖屏最小化后的顶部蓝色胶囊横幅（查看视频聊天页面）。
class MobileActiveCallBar extends StatelessWidget {
  const MobileActiveCallBar({
    required this.strings,
    required this.onExpand,
    super.key,
  });

  static const double height = 44;
  final Strings strings;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final mgr = LiveSessionManager.instance;
    return ListenableBuilder(
      listenable: mgr,
      builder: (context, _) {
        if (!mgr.isMobileMinimized) return const SizedBox.shrink();
        final s = strings;
        return Padding(
          key: const ValueKey('mobile_active_call_bar'),
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xff4289c4), Color(0xff529bd6)],
              ),
              borderRadius: BorderRadius.circular(20),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x38000000),
                  blurRadius: 10,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: SizedBox(
              height: 38,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    TgAvatar(
                      id: mgr.chatId,
                      name: mgr.title,
                      url: mgr.avatarUrl,
                      size: 24,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onExpand,
                        child: Center(
                          child: Text(
                            s('liveViewCallPage'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Tg.text(
                              14,
                              color: const Color(0xffffffff),
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                    TgButton(
                      key: const ValueKey('mobile_active_bar_mute'),
                      label: s(mgr.muted ? 'liveUnmute' : 'liveMute'),
                      radius: 14,
                      padding: const EdgeInsets.all(6),
                      onPressed: () => unawaited(mgr.toggleMuteActive()),
                      child: LiveVectorIcon(
                        mgr.muted
                            ? LiveVectorIconKind.micOff
                            : LiveVectorIconKind.micOn,
                        size: 18,
                        color: const Color(0xffffffff),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 对照 Telegram Android `image-11.jpg`：竖屏最小化后的可拖动贴边悬浮球与弹出控制面板（扬声器/取消静音/挂断）。
class MobileCallPipOverlay extends StatefulWidget {
  const MobileCallPipOverlay({
    required this.strings,
    required this.onExpand,
    super.key,
  });

  final Strings strings;
  final VoidCallback onExpand;

  @override
  State<MobileCallPipOverlay> createState() => _MobileCallPipOverlayState();
}

class _MobileCallPipOverlayState extends State<MobileCallPipOverlay> {
  static const _bubbleSize = 58.0;
  static const _idleDelay = Duration(milliseconds: 2600);
  bool _dockedRight = true;
  double _topFraction = 0.40;
  Offset? _dragPos;
  bool _popupOpen = false;
  bool _idleTucked = false;
  Timer? _idleTimer;

  void _scheduleIdleTuck() {
    _idleTimer?.cancel();
    if (_popupOpen || _dragPos != null) return;
    _idleTimer = Timer(_idleDelay, () {
      if (!mounted || _popupOpen || _dragPos != null) return;
      setState(() => _idleTucked = true);
    });
  }

  void _wakeBubble({bool scheduleAgain = true}) {
    _idleTimer?.cancel();
    _idleTimer = null;
    _idleTucked = false;
    if (scheduleAgain) _scheduleIdleTuck();
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mgr = LiveSessionManager.instance;
    return ListenableBuilder(
      listenable: mgr,
      builder: (context, _) {
        if (!mgr.isMobileMinimized) {
          _popupOpen = false;
          _idleTucked = false;
          _idleTimer?.cancel();
          _idleTimer = null;
          return const SizedBox.shrink();
        }
        if (!_idleTucked && _idleTimer == null && !_popupOpen && _dragPos == null) {
          _scheduleIdleTuck();
        }
        return LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth;
            final maxH = constraints.maxHeight;
            final clampedTop = (maxH * _topFraction)
                .clamp(88.0, math.max(88.0, maxH - 130.0))
                .toDouble();
            final tucked = _idleTucked && !_popupOpen && _dragPos == null;
            final snappedLeft = _dockedRight
                ? (tucked ? maxW - _bubbleSize * 0.50 : maxW - _bubbleSize + 6)
                : (tucked ? -_bubbleSize * 0.50 : -6.0);
            final pos = _dragPos ?? Offset(snappedLeft, clampedTop);
            final onRight = pos.dx + _bubbleSize / 2 >= maxW / 2;

            final cardWidth = math.min(256.0, maxW - _bubbleSize - 32);
            final cardLeft = (onRight
                    ? (pos.dx - cardWidth - 10).clamp(12.0, maxW - cardWidth - 12)
                    : (pos.dx + _bubbleSize + 10).clamp(12.0, maxW - cardWidth - 12))
                .toDouble();
            final cardTop = (pos.dy - 48)
                .clamp(72.0, math.max(72.0, maxH - 220))
                .toDouble();
            final animDuration = _dragPos != null
                ? Duration.zero
                : const Duration(milliseconds: 260);

            return Stack(
              children: [
                if (_popupOpen)
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: () => setState(() {
                        _popupOpen = false;
                        _scheduleIdleTuck();
                      }),
                    ),
                  ),
                if (_popupOpen)
                  Positioned(
                    left: cardLeft,
                    top: cardTop,
                    width: cardWidth,
                    child: _PipControlCard(
                      mgr: mgr,
                      strings: widget.strings,
                      pointRight: onRight,
                      onOpenSheet: () {
                        setState(() => _popupOpen = false);
                        widget.onExpand();
                      },
                      onHangUp: () {
                        setState(() => _popupOpen = false);
                        unawaited(mgr.hangUpActive());
                      },
                    ),
                  ),
                AnimatedPositioned(
                  duration: animDuration,
                  curve: Curves.easeOutCubic,
                  left: pos.dx,
                  top: pos.dy,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 240),
                    opacity: tucked ? 0.56 : 1.0,
                    child: GestureDetector(
                      key: const ValueKey('mobile_call_pip_bubble'),
                      onTap: () => setState(() {
                        if (_idleTucked) {
                          _wakeBubble(scheduleAgain: true);
                          return;
                        }
                        _popupOpen = !_popupOpen;
                        _wakeBubble(scheduleAgain: !_popupOpen);
                      }),
                      onPanStart: (_) => setState(() {
                        _popupOpen = false;
                        _wakeBubble(scheduleAgain: false);
                        _dragPos = pos;
                      }),
                      onPanUpdate: (d) => setState(() {
                        final cur = _dragPos ?? pos;
                        _dragPos = Offset(
                          (cur.dx + d.delta.dx).clamp(-10.0, maxW - _bubbleSize + 10),
                          (cur.dy + d.delta.dy).clamp(64.0, maxH - 110.0),
                        );
                      }),
                      onPanEnd: (_) {
                        setState(() {
                          final cur = _dragPos ?? pos;
                          _dockedRight = cur.dx + _bubbleSize / 2 >= maxW / 2;
                          _topFraction = (cur.dy / math.max(1.0, maxH)).clamp(0.12, 0.82);
                          _dragPos = null;
                        });
                        _scheduleIdleTuck();
                      },
                      child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: mgr.speaking
                              ? const [Color(0xff3bc76e), Color(0xff239e56)]
                              : const [Color(0xff389be8), Color(0xff2279c9)],
                        ),
                        border: Border.all(
                          color: const Color(0x44ffffff),
                          width: 1.5,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x55000000),
                            blurRadius: 14,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: SizedBox.square(
                        dimension: _bubbleSize,
                        child: Center(
                          child: LiveVectorIcon(
                            mgr.muted
                                ? LiveVectorIconKind.micOff
                                : LiveVectorIconKind.micOn,
                            size: 26,
                            color: const Color(0xffffffff),
                          ),
                        ),
                      ),
                    ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _PipControlCard extends StatelessWidget {
  const _PipControlCard({
    required this.mgr,
    required this.strings,
    required this.pointRight,
    required this.onOpenSheet,
    required this.onHangUp,
  });

  final LiveSessionManager mgr;
  final Strings strings;
  final bool pointRight;
  final VoidCallback onOpenSheet;
  final VoidCallback onHangUp;

  @override
  Widget build(BuildContext context) {
    final s = strings;
    final countText = s('liveParticipantsCount').replaceFirst(
      '{count}',
      '${mgr.participantCount}',
    );
    return DecoratedBox(
      key: const ValueKey('mobile_call_pip_popup'),
      decoration: BoxDecoration(
        color: const Color(0xe8274d6e),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x28ffffff), width: 1),
        boxShadow: const [
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onOpenSheet,
              child: Row(
                children: [
                  TgAvatar(
                    id: mgr.chatId,
                    name: mgr.title,
                    url: mgr.avatarUrl,
                    size: 42,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          mgr.title.isNotEmpty ? mgr.title : s('liveVideoChat'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tg.text(
                            15.5,
                            color: const Color(0xffffffff),
                            weight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          countText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tg.text(12.5, color: const Color(0xffb9d4ec)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _PipCircleBtn(
                  icon: mgr.speakerphoneOn
                      ? LiveVectorIconKind.speakerOn
                      : LiveVectorIconKind.speakerOff,
                  label: s(mgr.speakerphoneOn ? 'liveSpeaker' : 'liveEarpiece'),
                  fill: const Color(0x36ffffff),
                  onTap: () => unawaited(mgr.toggleSpeakerphoneActive()),
                ),
                _PipCircleBtn(
                  icon: mgr.muted
                      ? LiveVectorIconKind.micOff
                      : LiveVectorIconKind.micOn,
                  label: s(mgr.muted ? 'liveUnmute' : 'liveMute'),
                  fill: mgr.muted
                      ? const Color(0x36ffffff)
                      : const Color(0xff3bc76e),
                  onTap: () => unawaited(mgr.toggleMuteActive()),
                ),
                _PipCircleBtn(
                  icon: LiveVectorIconKind.hangUp,
                  label: s('liveHangUp'),
                  fill: const Color(0xffd94646),
                  onTap: onHangUp,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PipCircleBtn extends StatelessWidget {
  const _PipCircleBtn({
    required this.icon,
    required this.label,
    required this.fill,
    required this.onTap,
  });

  final LiveVectorIconKind icon;
  final String label;
  final Color fill;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      DecoratedBox(
        decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
        child: TgButton(
          label: label,
          radius: 23,
          padding: EdgeInsets.zero,
          onPressed: onTap,
          child: SizedBox.square(
            dimension: 46,
            child: Center(
              child: LiveVectorIcon(
                icon,
                size: 21,
                color: const Color(0xffffffff),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 6),
      Text(
        label,
        style: Tg.text(11.5, color: const Color(0xffe7f1fa)),
      ),
    ],
  );
}
