import 'package:flutter/widgets.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/theme/theme.dart';
import 'live_controller.dart';
import 'live_icons.dart';
import 'live_models.dart';

/// 渲染视频通话主画面区：真实 LiveKit 远端/本地视频轨道、RTMP 外部推流画面状态以及优先级互斥提示条。
class LiveVideoStageView extends StatelessWidget {
  const LiveVideoStageView({
    required this.controller,
    required this.strings,
    required this.darkSurface,
    required this.accent,
    this.compact = false,
    super.key,
  });

  final LiveCallController controller;
  final Strings strings;
  final Color darkSurface;
  final Color accent;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final s = strings;
    final videoParticipant = controller.primaryVideoParticipant;
    final rtmpActive = controller.rtmpHasVideoInput;
    final rtmpWaiting = controller.rtmpStreamReadyMuted;
    final noticeKey = controller.priorityNotice;

    Widget content;
    if (rtmpActive) {
      final room = controller.currentRtmpRoom;
      content = _RtmpLiveStage(
        title: s('liveRtmpCameraActive'),
        subtitle: room != null
            ? '${room.width}x${room.height}  ${room.videoFrames} 帧'
            : '',
        audioMixed: controller.rtmpAudioMixedWithMic,
        audioActive: controller.rtmpHasAudioInput,
        strings: s,
        accent: accent,
      );
    } else if (videoParticipant != null && videoParticipant.videoTrack != null) {
      content = Stack(
        fit: StackFit.expand,
        children: [
          lk.VideoTrackRenderer(
            videoParticipant.videoTrack!,
            fit: lk.VideoViewFit.contain,
          ),
          Positioned(
            left: 12,
            bottom: 12,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xa6000000),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (videoParticipant.isSelf && controller.screenOn) ...[
                      const LiveVectorIcon(
                        LiveVectorIconKind.screenShare,
                        size: 14,
                        color: Color(0xffffffff),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      videoParticipant.name,
                      style: Tg.text(
                        12.5,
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
      );
    } else if (controller.screenOn || controller.cameraOn) {
      content = _LocalSourceFallbackStage(
        isScreen: controller.screenOn,
        label: controller.screenOn ? s('liveShareScreen') : s('liveVideo'),
        accent: accent,
      );
    } else if (rtmpWaiting) {
      content = _RtmpLiveStage(
        title: s('liveRtmpCameraMuted'),
        subtitle: s('liveRtmpWaiting'),
        audioMixed: controller.rtmpAudioMixedWithMic,
        audioActive: controller.rtmpHasAudioInput,
        strings: s,
        accent: accent,
      );
    } else {
      content = const SizedBox.shrink();
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(compact ? 14 : 16),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: darkSurface,
          borderRadius: BorderRadius.circular(compact ? 14 : 16),
          border: Border.all(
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
            if (controller.rtmpAudioMixedWithMic)
              Positioned(
                right: 12,
                bottom: 12,
                child: _StatusBannerPill(
                  text: s('liveRtmpAudioMixed'),
                  color: const Color(0xd91d5c40),
                ),
              )
            else if (controller.rtmpHasAudioInput)
              Positioned(
                right: 12,
                bottom: 12,
                child: _StatusBannerPill(
                  text: s('liveRtmpAudioActive'),
                  color: const Color(0xd91c4e80),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RtmpLiveStage extends StatelessWidget {
  const _RtmpLiveStage({
    required this.title,
    required this.subtitle,
    required this.audioMixed,
    required this.audioActive,
    required this.strings,
    required this.accent,
  });

  final String title;
  final String subtitle;
  final bool audioMixed;
  final bool audioActive;
  final Strings strings;
  final Color accent;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: LiveVectorIcon(
                LiveVectorIconKind.videoCamera,
                size: 32,
                color: accent,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Tg.text(
              15,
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
        DecoratedBox(
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.2),
            shape: BoxShape.circle,
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: LiveVectorIcon(
              isScreen
                  ? LiveVectorIconKind.screenShare
                  : LiveVectorIconKind.videoCamera,
              size: 30,
              color: accent,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          label,
          style: Tg.text(
            14,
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
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: Tg.text(12, color: const Color(0xffffffff)),
      ),
    ),
  );
}

/// 复刻 Telegram 通话成员卡片列表（包含实时麦克风/视频/屏幕共享图标及“邀请用户”入口）。
class LiveParticipantListCard extends StatelessWidget {
  const LiveParticipantListCard({
    required this.participants,
    required this.strings,
    required this.cardColor,
    required this.accent,
    required this.onInvite,
    this.mobile = false,
    super.key,
  });

  final List<LiveParticipant> participants;
  final Strings strings;
  final Color cardColor;
  final Color accent;
  final VoidCallback onInvite;
  final bool mobile;

  @override
  Widget build(BuildContext context) {
    final s = strings;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(14),
      ),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 6),
        children: [
          for (final member in participants)
            _ParticipantRow(
              member: member,
              strings: s,
              accent: accent,
            ),
          _InviteRow(
            label: s(mobile ? 'liveInviteMembers' : 'liveInviteUsers'),
            onTap: onInvite,
          ),
        ],
      ),
    );
  }
}

class _ParticipantRow extends StatelessWidget {
  const _ParticipantRow({
    required this.member,
    required this.strings,
    required this.accent,
  });

  final LiveParticipant member;
  final Strings strings;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final s = strings;
    final status = member.speaking
        ? s('liveSpeaking')
        : s('liveListening');
    final statusColor = member.speaking
        ? const Color(0xff52d17c)
        : accent;
    return SizedBox(
      height: 58,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: member.speaking
                      ? const Color(0xff52d17c)
                      : const Color(0x00000000),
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
    // 加号
    canvas.drawLine(Offset(w * 0.10, h * 0.50), Offset(w * 0.34, h * 0.50), p);
    canvas.drawLine(Offset(w * 0.22, h * 0.38), Offset(w * 0.22, h * 0.62), p);
    // 头像与肩部弧线
    canvas.drawCircle(Offset(w * 0.64, h * 0.32), w * 0.16, p);
    final shoulder = Path()
      ..moveTo(w * 0.38, h * 0.80)
      ..quadraticBezierTo(w * 0.64, h * 0.56, w * 0.90, h * 0.80);
    canvas.drawPath(shoulder, p);
  }

  @override
  bool shouldRepaint(_InvitePersonPainter old) => old.color != color;
}
