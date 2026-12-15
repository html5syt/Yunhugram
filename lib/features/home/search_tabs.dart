import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/controls/section_row.dart';
import '../../ui/motion.dart';
import '../../ui/painting/desktop_text.dart';
import '../../ui/theme/theme.dart';
import 'models.dart';

/// 对照 Telegram 全局搜索顶部分类标签（适配云湖实际对象与消息范围）。
enum HomeSearchTab {
  chats('searchTabChats'),
  users('searchTabUsers'),
  groups('searchTabGroups'),
  bots('searchTabBots'),
  messages('searchTabMessages');

  const HomeSearchTab(this.labelKey);
  final String labelKey;
}

/// Telegram 风格搜索分类横排选项卡：带平滑底部高亮指示条与悬停反馈。
class HomeSearchTabBar extends StatelessWidget {
  const HomeSearchTabBar({
    required this.selected,
    required this.strings,
    required this.desktop,
    required this.onSelect,
    super.key,
  });

  final HomeSearchTab selected;
  final Strings strings;
  final bool desktop;
  final ValueChanged<HomeSearchTab> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final height = desktop ? 38.0 : 40.0;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: desktop ? palette.desktopHeader.surface : palette.surface,
        border: Border(bottom: BorderSide(color: palette.divider, width: 0.5)),
      ),
      child: SizedBox(
        height: height,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: desktop ? 8 : 10),
          children: [
            for (final tab in HomeSearchTab.values)
              _SearchTabItem(
                key: ValueKey('search_tab_${tab.name}'),
                label: strings(tab.labelKey),
                active: tab == selected,
                desktop: desktop,
                onTap: () => onSelect(tab),
              ),
          ],
        ),
      ),
    );
  }
}

class _SearchTabItem extends StatefulWidget {
  const _SearchTabItem({
    required this.label,
    required this.active,
    required this.desktop,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool active, desktop;
  final VoidCallback onTap;

  @override
  State<_SearchTabItem> createState() => _SearchTabItemState();
}

class _SearchTabItemState extends State<_SearchTabItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final fg = widget.active
        ? palette.accentText
        : (_hovered ? palette.primaryText : palette.secondaryText);
    final duration = TgMotion.of(context, TgMotion.control);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Semantics(
        button: true,
        selected: widget.active,
        label: widget.label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: widget.desktop ? 10 : 12),
            child: IntrinsicWidth(
              child: Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  Center(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      style: widget.desktop
                          ? tgDesktopText(
                              13,
                              fg,
                              semibold: widget.active,
                            )
                          : Tg.text(
                              14,
                              color: fg,
                              weight: widget.active
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: AnimatedOpacity(
                      duration: duration,
                      curve: TgMotion.easeOutQuint,
                      opacity: widget.active ? 1.0 : 0.0,
                      child: Container(
                        height: 2.5,
                        decoration: BoxDecoration(
                          color: palette.accentText,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(2),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 复刻 Telegram 搜索空关键词时的「常用联系人」横向圆形头像栏（含右上角未读数角标）。
class HomeSearchTopPeers extends StatelessWidget {
  const HomeSearchTopPeers({
    required this.conversations,
    required this.strings,
    required this.desktop,
    required this.onOpen,
    super.key,
  });

  final List<Conversation> conversations;
  final Strings strings;
  final bool desktop;
  final ValueChanged<Peer> onOpen;

  @override
  Widget build(BuildContext context) {
    if (conversations.isEmpty) return const SizedBox.shrink();
    final palette = TgTheme.of(context);
    final items = conversations.take(12).toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        TgSectionRow(
          title: strings('searchTopPeers'),
          style: desktop
              ? TgSectionStyle.desktopSearch
              : TgSectionStyle.android,
        ),
        SizedBox(
          height:
              (desktop ? 74 : 80) +
              MediaQuery.textScalerOf(context).scale(22),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(
              horizontal: desktop ? 10 : 12,
              vertical: 6,
            ),
            itemCount: items.length,
            separatorBuilder: (_, _) => SizedBox(width: desktop ? 4 : 6),
            itemBuilder: (context, index) {
              final row = items[index];
              final peer = row.peer;
              final unread = row.unread;
              final badgeText = unread > 999
                  ? '${unread ~/ 1000}K'
                  : '$unread';
              return _TopPeerTile(
                key: ValueKey('top_peer_${peer.key}'),
                peer: peer,
                unread: unread,
                muted: row.muted,
                badgeText: badgeText,
                desktop: desktop,
                palette: palette,
                onTap: () => onOpen(peer),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _TopPeerTile extends StatefulWidget {
  const _TopPeerTile({
    required this.peer,
    required this.unread,
    required this.muted,
    required this.badgeText,
    required this.desktop,
    required this.palette,
    required this.onTap,
    super.key,
  });

  final Peer peer;
  final int unread;
  final bool muted, desktop;
  final String badgeText;
  final TgPalette palette;
  final VoidCallback onTap;

  @override
  State<_TopPeerTile> createState() => _TopPeerTileState();
}

class _TopPeerTileState extends State<_TopPeerTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final avatarSize = widget.desktop ? 48.0 : 52.0;
    final badgeBg = widget.muted
        ? p.dialogRow.mutedUnread
        : p.accentText;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: TgMotion.of(context, TgMotion.hover),
          width: widget.desktop ? 64 : 68,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          decoration: BoxDecoration(
            color: _hovered ? p.rowHighlight : const Color(0x00000000),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: avatarSize + 6,
                height: avatarSize + 2,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    TgAvatar(
                      id: widget.peer.id,
                      name: widget.peer.title,
                      url: widget.peer.avatar,
                      size: avatarSize,
                    ),
                    if (widget.unread > 0)
                      PositionedDirectional(
                        end: -1,
                        top: -1,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: badgeBg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: widget.desktop
                                  ? p.desktopHeader.surface
                                  : p.surface,
                              width: 1.5,
                            ),
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minWidth: 18,
                              minHeight: 18,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              child: Center(
                                child: Text(
                                  widget.badgeText,
                                  style: Tg.text(
                                    10.5,
                                    color: const Color(0xffffffff),
                                    weight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Text(
                widget.peer.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: widget.desktop
                    ? tgDesktopText(11.5, p.primaryText)
                    : Tg.text(12, color: p.primaryText),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
