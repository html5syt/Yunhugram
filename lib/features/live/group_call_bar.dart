import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/glass/glass_surface.dart';
import '../../ui/theme/theme.dart';
import 'live_models.dart';

/// 复刻 Telegram 聊天顶部 `GroupCallBar` 横幅：
/// 桌面端沿用平板顶栏样式；竖屏/移动端对照 Telegram Android `image-10.jpg` 采用悬浮磨砂玻璃胶囊条。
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
  static const mobileCollapsedHeight = 56.0;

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
    return widget.desktop ? _buildDesktop(context) : _buildMobile(context);
  }

  Widget _buildMobile(BuildContext context) {
    final p = TgTheme.of(context);
    final s = widget.strings;
    final multi = widget.rooms.length > 1;
    final primary = widget.rooms.first;
    final primaryTitle = primary.title.isNotEmpty
        ? primary.title
        : s('liveVideoChat');
    final totalMembers = widget.rooms.fold<int>(0, (sum, r) => sum + r.count);
    final hasCreatorAvatar =
        primary.avatarUrl.isNotEmpty || primary.nickname.isNotEmpty;

    return Padding(
      key: const ValueKey('mobile_group_call_bar'),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: TgGlassSurface(
        radius: 24,
        rimWidth: .55,
        colors: p.chat.header,
        solid: TgGlassSurface.prefersSolidOf(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: GroupCallBar.collapsedHeight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
                child: Row(
                  children: [
                    if (multi)
                      _StackedAvatars(rooms: widget.rooms)
                    else if (hasCreatorAvatar)
                      TgAvatar(
                        id: primary.roomId,
                        name: primary.nickname.isNotEmpty
                            ? primary.nickname
                            : primaryTitle,
                        url: primary.avatarUrl,
                        size: 34,
                      )
                    else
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
                                14.5,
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
                              style: Tg.text(
                                12.5,
                                color: p.primaryText.withValues(alpha: 0.68),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xff3390ec),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: TgButton(
                        key: ValueKey(
                          multi
                              ? 'group_call_bar_expand'
                              : 'group_call_bar_join',
                        ),
                        label: multi && _expanded ? s('close') : s('liveJoin'),
                        radius: 16,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 15,
                          vertical: 6,
                        ),
                        onPressed: multi
                            ? () => setState(() => _expanded = !_expanded)
                            : () => widget.onJoinRoom(primary),
                        child: Text(
                          multi && _expanded ? s('close') : s('liveJoin'),
                          style: Tg.text(
                            13.5,
                            color: const Color(0xffffffff),
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (multi && _expanded) ...[
              Container(
                height: 0.5,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                color: p.primaryText.withValues(alpha: 0.12),
              ),
              ..._buildExpandedRows(p, s, glass: true),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDesktop(BuildContext context) {
    final p = TgTheme.of(context);
    final s = widget.strings;
    final multi = widget.rooms.length > 1;
    final primary = widget.rooms.first;
    final primaryTitle = primary.title.isNotEmpty
        ? primary.title
        : s('liveVideoChat');
    final totalMembers = widget.rooms.fold<int>(0, (sum, r) => sum + r.count);

    return DecoratedBox(
      key: const ValueKey('desktop_group_call_bar'),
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
                          _expanded ? s('close') : s('liveJoin'),
                          style: Tg.text(
                            12.5,
                            color: p.accentText,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ] else ...[
                    if (primary.avatarUrl.isNotEmpty) ...[
                      TgAvatar(
                        id: primary.roomId,
                        name: primary.nickname.isNotEmpty
                            ? primary.nickname
                            : primaryTitle,
                        url: primary.avatarUrl,
                        size: 26,
                      ),
                      const SizedBox(width: 10),
                    ],
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: p.accentText,
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: TgButton(
                        key: const ValueKey('group_call_bar_join'),
                        label: s('liveJoin'),
                        radius: 15,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 5,
                        ),
                        onPressed: () => widget.onJoinRoom(primary),
                        child: Text(
                          s('liveJoin'),
                          style: Tg.text(
                            13,
                            color: const Color(0xffffffff),
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (multi && _expanded) ...[
            Container(height: 0.5, color: p.divider),
            ..._buildExpandedRows(p, s, glass: false),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildExpandedRows(
    TgPalette p,
    Strings s, {
    required bool glass,
  }) {
    final titleColor = p.primaryText;
    final subColor = glass
        ? p.primaryText.withValues(alpha: 0.68)
        : p.secondaryText;
    final joinColor = glass ? const Color(0xff3390ec) : p.accentText;
    return [
      for (final room in widget.rooms)
        SizedBox(
          height: 46,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                TgAvatar(
                  id: room.roomId,
                  name: room.nickname.isNotEmpty
                      ? room.nickname
                      : (room.title.isNotEmpty ? room.title : s('liveVideoChat')),
                  url: room.avatarUrl,
                  size: 30,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        room.title.isNotEmpty ? room.title : s('liveVideoChat'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tg.text(
                          13.5,
                          color: titleColor,
                          weight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        s('liveParticipantsCount').replaceFirst(
                          '{count}',
                          '${room.count}',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tg.text(11.5, color: subColor),
                      ),
                    ],
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: joinColor,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: TgButton(
                    key: ValueKey('group_call_join_${room.roomId}'),
                    label: s('liveJoin'),
                    radius: 14,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    onPressed: () => widget.onJoinRoom(room),
                    child: Text(
                      s('liveJoin'),
                      style: Tg.text(
                        12.5,
                        color: const Color(0xffffffff),
                        weight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      if (widget.onStartNew != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
          child: Align(
            alignment: Alignment.centerRight,
            child: TgTextButton(
              s('liveStartVideoChat'),
              onPressed: widget.onStartNew!,
            ),
          ),
        ),
    ];
  }
}

class _LiveWaveBadge extends StatelessWidget {
  const _LiveWaveBadge({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 30,
    height: 30,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        shape: BoxShape.circle,
      ),
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _bar(7, color),
            const SizedBox(width: 2.5),
            _bar(13, color),
            const SizedBox(width: 2.5),
            _bar(9, color),
          ],
        ),
      ),
    ),
  );

  Widget _bar(double h, Color c) => Container(
    width: 2.6,
    height: h,
    decoration: BoxDecoration(
      color: c,
      borderRadius: BorderRadius.circular(2),
    ),
  );
}

class _StackedAvatars extends StatelessWidget {
  const _StackedAvatars({required this.rooms});
  final List<LiveRoomInfo> rooms;

  @override
  Widget build(BuildContext context) {
    final slice = rooms.take(3).toList();
    final width = 26.0 + (slice.length - 1) * 14.0;
    return SizedBox(
      width: width,
      height: 28,
      child: Stack(
        children: [
          for (var i = 0; i < slice.length; i++)
            Positioned(
              left: i * 14.0,
              top: 1,
              child: TgAvatar(
                id: slice[i].roomId,
                name: slice[i].nickname.isNotEmpty
                    ? slice[i].nickname
                    : slice[i].title,
                url: slice[i].avatarUrl,
                size: 26,
              ),
            ),
        ],
      ),
    );
  }
}
