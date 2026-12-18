import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/theme/theme.dart';
import 'live_models.dart';

/// 复刻 Telegram 聊天顶部 `GroupCallBar` 横幅，并优雅支持同一群聊同时存在多个视频通话的展开切换。
class GroupCallBar extends StatefulWidget {
  const GroupCallBar({
    required this.rooms,
    required this.strings,
    required this.onJoinRoom,
    this.onStartNew,
    this.desktop = false,
    super.key,
  });

  static const collapsedHeight = 48.0;

  final List<LiveRoomInfo> rooms;
  final Strings strings;
  final ValueChanged<LiveRoomInfo> onJoinRoom;
  final VoidCallback? onStartNew;
  final bool desktop;

  @override
  State<GroupCallBar> createState() => _GroupCallBarState();
}

class _GroupCallBarState extends State<GroupCallBar> {
  bool _expanded = false;

  @override
  void didUpdateWidget(covariant GroupCallBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.rooms.length <= 1 && _expanded) {
      _expanded = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.rooms.isEmpty) return const SizedBox.shrink();
    final p = TgTheme.of(context);
    final s = widget.strings;
    final multi = widget.rooms.length > 1;
    final primary = widget.rooms.first;
    final primaryTitle = primary.title.isNotEmpty
        ? primary.title
        : s('liveVideoChat');
    final totalMembers = widget.rooms.fold<int>(0, (sum, r) => sum + r.count);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.bar.surface,
        border: Border(bottom: BorderSide(color: p.divider, width: 0.5)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: GroupCallBar.collapsedHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  _LiveWaveBadge(color: p.accentText),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: multi
                          ? () => setState(() => _expanded = !_expanded)
                          : () => widget.onJoinRoom(primary),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            multi
                                ? s('liveMultiRoomsBanner').replaceFirst(
                                    '{count}',
                                    '${widget.rooms.length}',
                                  )
                                : primaryTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Tg.text(
                              13.5,
                              color: p.primaryText,
                              weight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            s('liveParticipantsCount').replaceFirst(
                              '{count}',
                              '$totalMembers',
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Tg.text(12, color: p.secondaryText),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (multi) ...[
                    const SizedBox(width: 8),
                    _StackedAvatars(rooms: widget.rooms),
                    const SizedBox(width: 8),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: p.accentText.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: TgButton(
                        key: const ValueKey('group_call_bar_expand'),
                        label: _expanded ? s('close') : s('liveJoin'),
                        radius: 14,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 5,
                        ),
                        onPressed: () => setState(() => _expanded = !_expanded),
                        child: Text(
                          _expanded ? s('close') : '${widget.rooms.length}',
                          style: Tg.text(
                            12.5,
                            color: p.accentText,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ] else ...[
                    const SizedBox(width: 10),
                    _JoinPill(
                      label: s('liveJoin'),
                      accent: p.accentText,
                      onTap: () => widget.onJoinRoom(primary),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (multi && _expanded)
            ColoredBox(
              color: p.brightness == Brightness.dark
                  ? const Color(0x33000000)
                  : p.groupedSurface.withValues(alpha: 0.7),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final room in widget.rooms)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
                      child: Row(
                        children: [
                          TgAvatar(
                            id: room.roomId.isNotEmpty
                                ? room.roomId
                                : room.userId,
                            name: room.title.isNotEmpty
                                ? room.title
                                : room.nickname,
                            url: room.avatarUrl,
                            size: 32,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  room.title.isNotEmpty
                                      ? room.title
                                      : s('liveVideoChat'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Tg.text(
                                    13.5,
                                    color: p.primaryText,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  [
                                    if (room.nickname.isNotEmpty) room.nickname,
                                    s('liveParticipantsCount').replaceFirst(
                                      '{count}',
                                      '${room.count}',
                                    ),
                                  ].join('  '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Tg.text(11.5, color: p.secondaryText),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          _JoinPill(
                            label: s('liveJoin'),
                            accent: p.accentText,
                            onTap: () => widget.onJoinRoom(room),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _JoinPill extends StatelessWidget {
  const _JoinPill({
    required this.label,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: accent,
      borderRadius: BorderRadius.circular(14),
    ),
    child: TgButton(
      label: label,
      radius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      onPressed: onTap,
      child: Text(
        label,
        style: Tg.text(12.5, color: const Color(0xffffffff), weight: FontWeight.w600),
      ),
    ),
  );
}

class _StackedAvatars extends StatelessWidget {
  const _StackedAvatars({required this.rooms});
  final List<LiveRoomInfo> rooms;

  @override
  Widget build(BuildContext context) {
    final shown = rooms.take(3).toList();
    return SizedBox(
      width: 24.0 + (shown.length - 1) * 14.0,
      height: 24,
      child: Stack(
        children: [
          for (var i = 0; i < shown.length; i++)
            Positioned(
              left: i * 14.0,
              child: TgAvatar(
                id: shown[i].roomId,
                name: shown[i].nickname.isNotEmpty
                    ? shown[i].nickname
                    : shown[i].title,
                url: shown[i].avatarUrl,
                size: 24,
              ),
            ),
        ],
      ),
    );
  }
}

class _LiveWaveBadge extends StatelessWidget {
  const _LiveWaveBadge({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      shape: BoxShape.circle,
    ),
    child: SizedBox.square(
      dimension: 30,
      child: Center(
        child: CustomPaint(
          size: const Size(16, 14),
          painter: _LiveWavePainter(color),
        ),
      ),
    ),
  );
}

class _LiveWavePainter extends CustomPainter {
  const _LiveWavePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    final cy = size.height / 2;
    canvas.drawLine(Offset(3, cy - 3.5), Offset(3, cy + 3.5), paint);
    canvas.drawLine(Offset(8, cy - 6), Offset(8, cy + 6), paint);
    canvas.drawLine(Offset(13, cy - 4), Offset(13, cy + 4), paint);
  }

  @override
  bool shouldRepaint(_LiveWavePainter old) => old.color != color;
}
