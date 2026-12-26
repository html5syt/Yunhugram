import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import 'dart:math' as math;
import '../../ui/theme/theme.dart';
import 'live_controller.dart';
import 'live_icons.dart';
import 'live_models.dart';
import 'live_stream_stats.dart';

export 'live_fullscreen_view.dart';

/// 渲染视频通话主画面区：支持单路/多路视频网格、点击固定或切换焦点画面、RTMP 真实外部画面渲染及优先级互斥提示条。
class LiveVideoStageView extends StatelessWidget {
  const LiveVideoStageView({
    required this.controller,
    required this.strings,
    required this.darkSurface,
    required this.accent,
    this.compact = false,
    this.edgeToEdge = false,
    this.onFullscreenParticipant,
    super.key,
  });

  final LiveCallController controller;
  final Strings strings;
  final Color darkSurface;
  final Color accent;
  final bool compact;
  final bool edgeToEdge;
  final ValueChanged<LiveParticipant>? onFullscreenParticipant;

  @override
  Widget build(BuildContext context) {
    final s = strings;
    final videos = controller.videoParticipants;
    final pinnedId = controller.pinnedVideoParticipantId;
    final rtmpActive = controller.rtmpHasVideoInput;
    final rtmpWaiting = controller.rtmpStreamReadyMuted;
    final noticeKey = controller.priorityNotice;

    LiveParticipant? pinnedParticipant;
    if (pinnedId != null && pinnedId.isNotEmpty) {
      for (final p in videos) {
        if (p.id == pinnedId) {
          pinnedParticipant = p;
          break;
        }
      }
    }

    Widget content;
    if (videos.isNotEmpty) {
      if (pinnedParticipant != null && videos.length > 1) {
        final others = videos.where((p) => p.id != pinnedParticipant!.id).toList();
        content = Column(
          children: [
            Expanded(
              child: _VideoParticipantTile(
                participant: pinnedParticipant,
                controller: controller,
                strings: s,
                accent: accent,
                pinned: true,
                showPinBadge: true,
                onTap: () => controller.togglePinVideo(pinnedParticipant!.id),
                onFullscreen: onFullscreenParticipant == null ? null : () => onFullscreenParticipant!(pinnedParticipant!),
              ),
            ),
            SizedBox(
              height: compact ? 74 : 96,
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  itemCount: others.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (_, idx) {
                    final item = others[idx];
                    return AspectRatio(
                      aspectRatio: 16 / 10,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: _VideoParticipantTile(
                          participant: item,
                          controller: controller,
                          strings: s,
                          accent: accent,
                          pinned: false,
                          showPinBadge: false,
                          mini: true,
                          onTap: () => controller.togglePinVideo(item.id),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        );
      } else if (videos.length == 1) {
        final single = videos.first;
        content = _VideoParticipantTile(
          participant: single,
          controller: controller,
          strings: s,
          accent: accent,
          pinned: false,
          showPinBadge: false,
          onTap: null,
          onFullscreen: onFullscreenParticipant == null ? null : () => onFullscreenParticipant!(single),
        );
      } else {
        // 多人同时开启视频：采用 Telegram 风格自适应网格布局，点击任意画面即可放大固定。
        final cols = videos.length <= 2 ? (compact ? 1 : 2) : 2;
        content = GridView.builder(
          padding: const EdgeInsets.all(6),
          physics: videos.length <= 4
              ? const NeverScrollableScrollPhysics()
              : const BouncingScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            childAspectRatio: compact ? 1.55 : 1.38,
          ),
          itemCount: videos.length,
          itemBuilder: (_, idx) {
            final item = videos[idx];
            return ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: _VideoParticipantTile(
                participant: item,
                controller: controller,
                strings: s,
                accent: accent,
                pinned: false,
                showPinBadge: true,
                onTap: () => controller.togglePinVideo(item.id),
                onFullscreen: onFullscreenParticipant == null ? null : () => onFullscreenParticipant!(item),
              ),
            );
          },
        );
      }
    } else if (rtmpActive) {
      content = _RtmpVideoSurface(
        bytes: controller.rtmpPreviewBytes,
        room: controller.currentRtmpRoom,
        title: s('liveRtmpCameraActive'),
        subtitle: controller.currentRtmpRoom != null
            ? '${controller.currentRtmpRoom!.width}x${controller.currentRtmpRoom!.height}  ${controller.currentRtmpRoom!.videoFrames} 帧'
            : '',
        accent: accent,
      );
    } else if (controller.screenOn || controller.cameraOn) {
      content = _LocalSourceFallbackStage(
        isScreen: controller.screenOn,
        label: controller.screenOn ? s('liveShareScreen') : s('liveVideo'),
        accent: accent,
      );
    } else if (rtmpWaiting) {
      content = _RtmpVideoSurface(
        bytes: null,
        room: controller.currentRtmpRoom,
        title: s('liveRtmpCameraMuted'),
        subtitle: s('liveRtmpWaiting'),
        accent: accent,
      );
    } else {
      content = const SizedBox.shrink();
    }

    final radius = edgeToEdge ? 0.0 : (compact ? 14.0 : 12.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: darkSurface,
          borderRadius: BorderRadius.circular(radius),
          border: edgeToEdge
              ? null
              : Border.all(
                  color: const Color(0x1fffffff),
                  width: 0.5,
                ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            content,
            if (noticeKey != null)
              Positioned(
                left: 12,
                right: 12,
                top: 10,
                child: _StatusBannerPill(
                  text: s(noticeKey),
                  color: const Color(0xd925303d),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _VideoParticipantTile extends StatefulWidget {
  const _VideoParticipantTile({
    required this.participant,
    required this.controller,
    required this.strings,
    required this.accent,
    required this.pinned,
    required this.showPinBadge,
    this.mini = false,
    this.onTap,
    this.onFullscreen,
  });

  final LiveParticipant participant;
  final LiveCallController controller;
  final Strings strings;
  final Color accent;
  final bool pinned;
  final bool showPinBadge;
  final bool mini;
  final VoidCallback? onTap;
  final VoidCallback? onFullscreen;

  @override
  State<_VideoParticipantTile> createState() => _VideoParticipantTileState();
}

class _VideoParticipantTileState extends State<_VideoParticipantTile> {
  bool _showStats = false;

  @override
  Widget build(BuildContext context) {
    final participant = widget.participant;
    final controller = widget.controller;
    final strings = widget.strings;
    final accent = widget.accent;
    final pinned = widget.pinned;
    final showPinBadge = widget.showPinBadge;
    final mini = widget.mini;
    final onTap = widget.onTap;
    final onFullscreen = widget.onFullscreen;
    final locallyMuted = controller.isParticipantAudioMuted(participant.id);

    final isLocalRtmp = participant.isSelf && controller.rtmpHasVideoInput;
    final Widget surface;
    if (isLocalRtmp && participant.videoTrack == null) {
      final room = controller.currentRtmpRoom;
      surface = _RtmpVideoSurface(
        bytes: controller.rtmpPreviewBytes,
        room: room,
        title: strings('liveRtmpCameraActive'),
        subtitle: room != null
            ? '${room.width}x${room.height}  ${room.videoFrames} 帧'
            : '',
        accent: accent,
      );
    } else if (participant.videoTrack != null) {
      final disableMirror =
          participant.isSelf &&
          (controller.rtmpHasVideoInput || participant.screenOn);
      surface = lk.VideoTrackRenderer(
        participant.videoTrack!,
        fit: lk.VideoViewFit.contain,
        mirrorMode: disableMirror
            ? lk.VideoViewMirrorMode.off
            : lk.VideoViewMirrorMode.auto,
      );
    } else {
      surface = const SizedBox.shrink();
    }

    final tile = DecoratedBox(
      decoration: const BoxDecoration(
        color: Color(0xff0b1118),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          surface,
          // 左下角讲话人名称 + 共享/摄像头标记（对齐 Telegram Desktop image-2.png）
          Positioned(
            left: mini ? 6 : 12,
            bottom: mini ? 6 : 12,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0x99000000),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: mini ? 6 : 9,
                  vertical: mini ? 3 : 4,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (participant.screenOn) ...[
                      LiveVectorIcon(
                        LiveVectorIconKind.screenShare,
                        size: mini ? 11 : 13,
                        color: const Color(0xffffffff),
                      ),
                      const SizedBox(width: 5),
                    ],
                    Text(
                      participant.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tg.text(
                        mini ? 11 : 12.5,
                        color: const Color(0xffffffff),
                        weight: FontWeight.w600,
                      ),
                    ),
                    if (participant.signalQuality != LiveSignalQuality.unknown) ...[
                      const SizedBox(width: 6),
                      MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          key: ValueKey('live_signal_btn_${participant.id}'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setState(() => _showStats = !_showStats),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 2,
                              vertical: 2,
                            ),
                            child: LiveSignalQualityIcon(
                              quality: participant.signalQuality,
                              size: mini ? 11 : 13,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          // 右上角流详细信息叠加层（点击信号图标切换）
          if (_showStats && !mini)
            Positioned(
              top: showPinBadge ? 42 : 10,
              right: 10,
              child: LiveStreamStatsOverlay(
                controller: controller,
                participant: participant,
                strings: strings,
                compact: true,
                onClose: () => setState(() => _showStats = false),
              ),
            ),
          // 右下角单人扬声器静音按钮 + 全屏按钮
          Positioned(
            right: mini ? 6 : 12,
            bottom: mini ? 6 : 12,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: mini ? 4 : 8,
              children: [
                SizedBox.square(
                  dimension: mini ? 22 : 30,
                  child: TgButton(
                    key: ValueKey('live_speaker_mute_${participant.id}'),
                    label: strings(
                      locallyMuted
                          ? 'liveUnmuteParticipantAudio'
                          : 'liveMuteParticipantAudio',
                    ),
                    radius: mini ? 11 : 15,
                    padding: EdgeInsets.zero,
                    onPressed: () =>
                        controller.toggleParticipantAudioMute(participant.id),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: locallyMuted
                            ? const Color(0xcce05a5a)
                            : const Color(0x99000000),
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: LiveVectorIcon(
                          locallyMuted
                              ? LiveVectorIconKind.speakerOff
                              : LiveVectorIconKind.speakerOn,
                          size: mini ? 12 : 15,
                          color: (!locallyMuted && participant.speaking)
                              ? const Color(0xff52d17c)
                              : const Color(0xffffffff),
                        ),
                      ),
                    ),
                  ),
                ),
                if (!mini && onFullscreen != null)
                  SizedBox.square(
                    dimension: 30,
                    child: TgButton(
                      key: ValueKey('live_fullscreen_${participant.id}'),
                      label: strings('liveFullscreen'),
                      radius: 15,
                      padding: EdgeInsets.zero,
                      onPressed: onFullscreen,
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          color: Color(0x99000000),
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: LiveVectorIcon(
                            LiveVectorIconKind.fullscreen,
                            size: 16,
                            color: Color(0xffffffff),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (showPinBadge)
            Positioned(
              right: 10,
              top: 10,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: pinned ? accent : const Color(0x88000000),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      LiveVectorIcon(
                        LiveVectorIconKind.pinWindow,
                        size: 12,
                        color: const Color(0xffffffff),
                        filled: pinned,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        strings(pinned ? 'liveUnpinVideo' : 'livePinVideo'),
                        style: Tg.text(
                          11,
                          color: const Color(0xffffffff),
                          weight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    if (onTap == null) return tile;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: tile,
    );
  }
}

class _RtmpVideoSurface extends StatelessWidget {
  const _RtmpVideoSurface({
    required this.bytes,
    required this.room,
    required this.title,
    required this.subtitle,
    required this.accent,
  });

  final Uint8List? bytes;
  final RtmpRoomStatus? room;
  final String title;
  final String subtitle;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    if (bytes != null && bytes!.isNotEmpty) {
      return Image.memory(
        bytes!,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        width: double.infinity,
        height: double.infinity,
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LiveVectorIcon(
              LiveVectorIconKind.videoCamera,
              size: 40,
              color: accent,
            ),
            const SizedBox(height: 10),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Tg.text(
                14.5,
                color: const Color(0xffffffff),
                weight: FontWeight.w600,
              ),
            ),
            if (subtitle.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: Tg.text(12.5, color: const Color(0x99ffffff)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LocalSourceFallbackStage extends StatelessWidget {
  const _LocalSourceFallbackStage({
    required this.isScreen,
    required this.label,
    required this.accent,
  });

  final bool isScreen;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LiveVectorIcon(
          isScreen
              ? LiveVectorIconKind.screenShare
              : LiveVectorIconKind.videoCamera,
          size: 40,
          color: accent,
        ),
        const SizedBox(height: 10),
        Text(
          label,
          style: Tg.text(
            14.5,
            color: const Color(0xffffffff),
            weight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

class _StatusBannerPill extends StatelessWidget {
  const _StatusBannerPill({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Center(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Text(
          text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: Tg.text(12, color: const Color(0xffffffff)),
        ),
      ),
    ),
  );
}

/// 成员卡片：参照 Telegram Desktop `image-2.png` 顶部对齐与深蓝卡片样式（支持点击带视频成员切换主画面）。
class LiveParticipantListCard extends StatelessWidget {
  const LiveParticipantListCard({
    required this.participants,
    required this.strings,
    required this.cardColor,
    required this.accent,
    required this.onInvite,
    this.connectionState = LiveConnectionState.connected,
    this.kickedDuplicate = false,
    this.pinnedVideoParticipantId,
    this.onTapParticipant,
    this.mobile = false,
    this.embedded = false,
    super.key,
  });

  final List<LiveParticipant> participants;
  final Strings strings;
  final Color cardColor;
  final Color accent;
  final VoidCallback onInvite;
  final LiveConnectionState connectionState;
  final bool kickedDuplicate;
  final String? pinnedVideoParticipantId;
  final ValueChanged<LiveParticipant>? onTapParticipant;
  final bool mobile;
  final bool embedded;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(mobile ? 16 : 12),
    child: ColoredBox(
      color: cardColor,
      child: ListView.separated(
        shrinkWrap: true,
        physics: embedded ? const NeverScrollableScrollPhysics() : null,
        padding: const EdgeInsets.symmetric(vertical: 6),
        itemCount: participants.length + 1,
        separatorBuilder: (_, _) => const Padding(
          padding: EdgeInsets.only(left: 64),
          child: ColoredBox(
            color: Color(0x14ffffff),
            child: SizedBox(height: 0.5),
          ),
        ),
        itemBuilder: (_, index) {
          if (index == 0) {
            return _InviteRow(
              label: strings('liveInviteMembers'),
              onTap: onInvite,
            );
          }
          final member = participants[index - 1];
          final hasVideo = member.videoTrack != null || member.cameraOn || member.screenOn;
          return _ParticipantRow(
            member: member,
            strings: strings,
            accent: accent,
            connectionState: connectionState,
            kickedDuplicate: kickedDuplicate,
            pinned: pinnedVideoParticipantId == member.id,
            onTap: hasVideo && onTapParticipant != null
                ? () => onTapParticipant!(member)
                : null,
          );
        },
      ),
    ),
  );
}

class _ParticipantRow extends StatelessWidget {
  const _ParticipantRow({
    required this.member,
    required this.strings,
    required this.accent,
    required this.connectionState,
    required this.kickedDuplicate,
    required this.pinned,
    this.onTap,
  });

  final LiveParticipant member;
  final Strings strings;
  final Color accent;
  final LiveConnectionState connectionState;
  final bool kickedDuplicate;
  final bool pinned;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final disconnected =
        kickedDuplicate || connectionState == LiveConnectionState.ended;
    final failed = connectionState == LiveConnectionState.failed;
    final connecting = connectionState == LiveConnectionState.connecting;
    final reconnecting =
        connectionState == LiveConnectionState.reconnecting ||
        member.connectionLost;

    final String status;
    final Color statusColor;
    if (disconnected) {
      status = strings('liveDisconnected');
      statusColor = const Color(0xffef6c6c);
    } else if (failed && member.isSelf) {
      status = strings('liveConnectionFailed');
      statusColor = const Color(0xffef6c6c);
    } else if (connecting && member.isSelf) {
      status = strings('liveConnecting');
      statusColor = const Color(0x99ffffff);
    } else if (reconnecting) {
      status = strings('liveReconnecting');
      statusColor = const Color(0xfff0b24a);
    } else if (member.speaking) {
      status = strings('liveSpeaking');
      statusColor = const Color(0xff52d17c);
    } else if (member.screenOn) {
      status = strings('liveShareScreen');
      statusColor = accent;
    } else if (member.cameraOn) {
      status = strings('liveVideo');
      statusColor = accent;
    } else {
      status = strings('liveInCall');
      statusColor = const Color(0x88ffffff);
    }

    final row = SizedBox(
      height: 58,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: member.speaking
                      ? const Color(0xff52d17c)
                      : (pinned ? accent : const Color(0x00000000)),
                  width: 2,
                ),
              ),
              child: TgAvatar(
                id: member.id,
                name: member.name,
                url: member.avatar,
                size: 40,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    member.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tg.text(
                      14.5,
                      color: const Color(0xffffffff),
                      weight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      if (member.screenOn) ...[
                        LiveVectorIcon(
                          LiveVectorIconKind.screenShare,
                          size: 13,
                          color: statusColor,
                        ),
                        const SizedBox(width: 4),
                      ] else if (member.cameraOn) ...[
                        LiveVectorIcon(
                          LiveVectorIconKind.videoCamera,
                          size: 13,
                          color: statusColor,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          status,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tg.text(12.5, color: statusColor),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (member.signalQuality != LiveSignalQuality.unknown) ...[
              LiveSignalQualityIcon(
                quality: member.signalQuality,
                size: 15,
              ),
              const SizedBox(width: 10),
            ],
            LiveVectorIcon(
              member.muted
                  ? LiveVectorIconKind.micOff
                  : LiveVectorIconKind.micOn,
              size: 19,
              color: member.speaking
                  ? const Color(0xff52d17c)
                  : const Color(0x88ffffff),
            ),
          ],
        ),
      ),
    );
    if (onTap == null) return row;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: row,
    );
  }
}

class _InviteRow extends StatelessWidget {
  const _InviteRow({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TgButton(
    key: const ValueKey('live_invite_users'),
    label: label,
    radius: 10,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    onPressed: onTap,
    child: Row(
      children: [
        const SizedBox(
          width: 36,
          child: Center(
            child: _InvitePersonIcon(color: Color(0x99ffffff)),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            style: Tg.text(14.5, color: const Color(0xb8ffffff)),
          ),
        ),
      ],
    ),
  );
}

class _InvitePersonIcon extends StatelessWidget {
  const _InvitePersonIcon({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 22,
    child: CustomPaint(painter: _InvitePersonPainter(color)),
  );
}

class _InvitePersonPainter extends CustomPainter {
  const _InvitePersonPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final w = size.width;
    final h = size.height;
    canvas.drawLine(Offset(w * 0.10, h * 0.50), Offset(w * 0.34, h * 0.50), p);
    canvas.drawLine(Offset(w * 0.22, h * 0.38), Offset(w * 0.22, h * 0.62), p);
    canvas.drawCircle(Offset(w * 0.64, h * 0.32), w * 0.16, p);
    final shoulder = Path()
      ..moveTo(w * 0.38, h * 0.80)
      ..quadraticBezierTo(w * 0.64, h * 0.56, w * 0.90, h * 0.80);
    canvas.drawPath(shoulder, p);
  }

  @override
  bool shouldRepaint(_InvitePersonPainter old) => old.color != color;
}

/// 特定用户画面的全屏展示视图：支持像图片一样自由缩放与拖拽，左下角始终保留用户标识与信号质量，右下角提供退出全屏按钮。
/// 对照 Telegram Android `GroupCallActivity` / `GroupCallGridCell` 构建移动端视频区 Sliver：
/// - 存在 2 路及以上视频且未固定焦点时，以可滚动宫格视图（竖屏 2 列、横屏 3 列，单格近似方形）展示；
/// - 点击某一路视频固定为焦点时，顶部展示大图、下方展示其余视频缩略横条；
/// - 单路视频或等待 RTMP 流时展示自适应比例主画面，彻底消除固定 220px 挤压问题。
List<Widget> buildMobileLiveStageSlivers({
  required BuildContext context,
  required LiveCallController controller,
  required Strings strings,
  required Color darkSurface,
  required Color accent,
  required ValueChanged<LiveParticipant> onFullscreenParticipant,
}) {
  final videos = controller.videoParticipants;
  final pinnedId = controller.pinnedVideoParticipantId;
  final rtmpWaiting = controller.rtmpStreamReadyMuted;
  final noticeKey = controller.priorityNotice;

  LiveParticipant? pinned;
  if (pinnedId != null && pinnedId.isNotEmpty) {
    for (final p in videos) {
      if (p.id == pinnedId) {
        pinned = p;
        break;
      }
    }
  }

  final size = MediaQuery.sizeOf(context);
  final landscape = size.width >= size.height;
  final slivers = <Widget>[];

  if (noticeKey != null) {
    slivers.add(
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
        sliver: SliverToBoxAdapter(
          child: Center(
            child: _StatusBannerPill(
              text: strings(noticeKey),
              color: const Color(0xcc111722),
            ),
          ),
        ),
      ),
    );
  }

  if (videos.length >= 2 && pinned == null) {
    final cols = landscape ? 3 : 2;
    slivers.add(
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        sliver: SliverGrid(
          key: const ValueKey('live_mobile_video_grid'),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: landscape ? 1.12 : 0.96,
          ),
          delegate: SliverChildBuilderDelegate(
            (_, idx) {
              final item = videos[idx];
              return ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: ColoredBox(
                  color: darkSurface,
                  child: _VideoParticipantTile(
                    participant: item,
                    controller: controller,
                    strings: strings,
                    accent: accent,
                    pinned: false,
                    showPinBadge: false,
                    mini: false,
                    onTap: () => controller.togglePinVideo(item.id),
                    onFullscreen: () => onFullscreenParticipant(item),
                  ),
                ),
              );
            },
            childCount: videos.length,
          ),
        ),
      ),
    );
    return slivers;
  }

  if (videos.length >= 2 && pinned != null) {
    final others = videos.where((p) => p.id != pinned!.id).toList();
    final stageH = math.min(size.height * 0.42, math.max(220.0, size.width * 0.68));
    slivers.add(
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        sliver: SliverToBoxAdapter(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: ColoredBox(
                  color: darkSurface,
                  child: SizedBox(
                    height: stageH,
                    width: double.infinity,
                    child: _VideoParticipantTile(
                      participant: pinned,
                      controller: controller,
                      strings: strings,
                      accent: accent,
                      pinned: true,
                      showPinBadge: true,
                      onTap: () => controller.togglePinVideo(pinned!.id),
                      onFullscreen: () => onFullscreenParticipant(pinned!),
                    ),
                  ),
                ),
              ),
              if (others.isNotEmpty) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 98,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: others.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, idx) {
                      final item = others[idx];
                      return SizedBox(
                        width: 112,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: ColoredBox(
                            color: darkSurface,
                            child: _VideoParticipantTile(
                              participant: item,
                              controller: controller,
                              strings: strings,
                              accent: accent,
                              pinned: false,
                              showPinBadge: false,
                              mini: true,
                              onTap: () => controller.togglePinVideo(item.id),
                              onFullscreen: () => onFullscreenParticipant(item),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return slivers;
  }

  if (videos.length == 1 || rtmpWaiting) {
    final stageH = math.min(280.0, math.max(200.0, size.width * 0.60));
    slivers.add(
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        sliver: SliverToBoxAdapter(
          child: SizedBox(
            height: stageH,
            child: LiveVideoStageView(
              controller: controller,
              strings: strings,
              darkSurface: darkSurface,
              accent: accent,
              compact: true,
              onFullscreenParticipant: onFullscreenParticipant,
            ),
          ),
        ),
      ),
    );
  }
  return slivers;
}
