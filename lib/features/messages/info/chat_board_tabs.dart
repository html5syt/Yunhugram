import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/avatar.dart';
import '../../../ui/button.dart';
import '../../../ui/motion.dart';
import '../../../ui/painting/desktop_text.dart';
import '../../../ui/theme/theme.dart';

class ChatBoardHeader extends StatelessWidget {
  const ChatBoardHeader({
    required this.title,
    required this.subtitle,
    required this.backLabel,
    required this.desktop,
    required this.onBack,
    this.trailing,
    super.key,
  });

  final String title, subtitle, backLabel;
  final bool desktop;
  final VoidCallback onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    return SizedBox(
      height: desktop ? 54 : 56,
      child: Row(
        children: [
          const SizedBox(width: 4),
          SizedBox.square(
            dimension: 44,
            child: TgButton(
              key: const ValueKey('boards_back'),
              label: backLabel,
              radius: 22,
              padding: EdgeInsets.zero,
              onPressed: onBack,
              child: Center(
                child: TgIcon(
                  'ic_ab_back',
                  size: desktop ? 20 : 24,
                  color: desktop ? p.secondaryText : p.bar.title,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: desktop
                      ? tgDesktopText(15, p.primaryText, semibold: true)
                      : Tg.text(17, color: p.bar.title, weight: FontWeight.w600),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: desktop
                      ? tgDesktopText(12, p.secondaryText)
                      : Tg.text(13, color: p.secondaryText),
                ),
              ],
            ),
          ),
          ?trailing,
          const SizedBox(width: 8),
        ],
      ),
    );
  }
}

/// 复刻 Telegram 群话题顶部横排分区栏：左侧可点击切换顶部/左侧栏布局，右侧展示「全部」与各群看板选项卡。
class ChatBoardTopicStrip extends StatelessWidget {
  const ChatBoardTopicStrip({
    required this.strings,
    required this.boards,
    required this.selectedIndex,
    required this.desktop,
    required this.boardName,
    required this.boardBotId,
    required this.onSelect,
    required this.onToggleLayout,
    super.key,
  });

  final Strings strings;
  final List<Map<String, dynamic>> boards;
  final int? selectedIndex;
  final bool desktop;
  final String Function(Map<String, dynamic>, int) boardName;
  final String Function(Map<String, dynamic>, int) boardBotId;
  final ValueChanged<int?> onSelect;
  final VoidCallback onToggleLayout;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final height = desktop ? 42.0 : 44.0;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: p.divider, width: 0.75)),
      ),
      child: SizedBox(
        height: height,
        child: Row(
          children: [
            const SizedBox(width: 8),
            if (desktop)
              SizedBox.square(
                dimension: 36,
                child: TgButton(
                  key: const ValueKey('board_layout_toggle'),
                label: strings('switchTopicsLayout'),
                radius: 18,
                padding: EdgeInsets.zero,
                onPressed: onToggleLayout,
                child: Center(
                  child: CustomPaint(
                    size: const Size.square(20),
                    painter: _TopicsLayoutIconPainter(
                      p.secondaryText,
                      sidebarMode: false,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 2),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsetsDirectional.only(end: 12),
                child: Row(
                  children: [
                    _TopicTab(
                      key: const ValueKey('board_tab_all'),
                      title: strings('allBoardsTab'),
                      selected: selectedIndex == null,
                      desktop: desktop,
                      onTap: () => onSelect(null),
                    ),
                    for (var i = 0; i < boards.length; i++)
                      _TopicTab(
                        key: ValueKey('board_tab_$i'),
                        title: boardName(boards[i], i),
                        selected: selectedIndex == i,
                        desktop: desktop,
                        leading: TgAvatar(
                          id: boardBotId(boards[i], i),
                          name: boardName(boards[i], i),
                          url: (boards[i]['botAvatar'] as String?) ?? '',
                          size: 18,
                        ),
                        onTap: () => onSelect(i),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 复刻 Telegram 群话题左侧竖排分区栏：点击顶部切换图标可在顶部横条与左侧栏之间自由切换。
class ChatBoardTopicSidebar extends StatelessWidget {
  const ChatBoardTopicSidebar({
    required this.strings,
    required this.boards,
    required this.selectedIndex,
    required this.desktop,
    required this.boardName,
    required this.boardBotId,
    required this.onSelect,
    required this.onToggleLayout,
    super.key,
  });

  final Strings strings;
  final List<Map<String, dynamic>> boards;
  final int? selectedIndex;
  final bool desktop;
  final String Function(Map<String, dynamic>, int) boardName;
  final String Function(Map<String, dynamic>, int) boardBotId;
  final ValueChanged<int?> onSelect;
  final VoidCallback onToggleLayout;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final width = desktop ? 196.0 : 148.0;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.surface,
        border: BorderDirectional(
          end: BorderSide(color: p.divider, width: 0.75),
        ),
      ),
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: SizedBox.square(
                  dimension: 36,
                  child: TgButton(
                    key: const ValueKey('board_layout_toggle'),
                    label: strings('switchTopicsLayout'),
                    radius: 18,
                    padding: EdgeInsets.zero,
                    onPressed: onToggleLayout,
                    child: Center(
                      child: CustomPaint(
                        size: const Size.square(20),
                        painter: _TopicsLayoutIconPainter(
                          p.accentText,
                          sidebarMode: true,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
                children: [
                  _SidebarTopicTile(
                    key: const ValueKey('board_tab_all'),
                    title: strings('allBoardsTab'),
                    selected: selectedIndex == null,
                    desktop: desktop,
                    onTap: () => onSelect(null),
                  ),
                  for (var i = 0; i < boards.length; i++)
                    _SidebarTopicTile(
                      key: ValueKey('board_tab_$i'),
                      title: boardName(boards[i], i),
                      selected: selectedIndex == i,
                      desktop: desktop,
                      leading: TgAvatar(
                        id: boardBotId(boards[i], i),
                        name: boardName(boards[i], i),
                        url: (boards[i]['botAvatar'] as String?) ?? '',
                        size: 20,
                      ),
                      onTap: () => onSelect(i),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SidebarTopicTile extends StatefulWidget {
  const _SidebarTopicTile({
    required this.title,
    required this.selected,
    required this.desktop,
    required this.onTap,
    this.leading,
    super.key,
  });

  final String title;
  final bool selected, desktop;
  final Widget? leading;
  final VoidCallback onTap;

  @override
  State<_SidebarTopicTile> createState() => _SidebarTopicTileState();
}

class _SidebarTopicTileState extends State<_SidebarTopicTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final bg = widget.selected
        ? p.accentText.withValues(alpha: 0.14)
        : (_hovered ? p.rowHighlight : const Color(0x00000000));
    final fg = widget.selected ? p.accentText : p.primaryText;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Semantics(
        button: true,
        selected: widget.selected,
        label: widget.title,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: TgMotion.of(context, TgMotion.control),
            curve: TgMotion.easeOutQuint,
            margin: const EdgeInsets.symmetric(vertical: 2),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                if (widget.leading case final icon?) ...[
                  icon,
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: widget.desktop
                        ? tgDesktopText(13, fg, semibold: widget.selected)
                        : Tg.text(
                            13.5,
                            color: fg,
                            weight: widget.selected
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TopicTab extends StatefulWidget {
  const _TopicTab({
    required this.title,
    required this.selected,
    required this.desktop,
    required this.onTap,
    this.leading,
    super.key,
  });

  final String title;
  final bool selected, desktop;
  final Widget? leading;
  final VoidCallback onTap;

  @override
  State<_TopicTab> createState() => _TopicTabState();
}

class _TopicTabState extends State<_TopicTab> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final textColor = widget.selected
        ? p.accentText
        : (_hovered ? p.primaryText : p.secondaryText);
    final motion = TgMotion.of(context, TgMotion.control);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Semantics(
        button: true,
        selected: widget.selected,
        label: widget.title,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: IntrinsicWidth(
              child: Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.leading case final icon?) ...[
                          icon,
                          const SizedBox(width: 6),
                        ],
                        Text(
                          widget.title,
                          maxLines: 1,
                          style: widget.desktop
                              ? tgDesktopText(
                                  13.5,
                                  textColor,
                                  semibold: widget.selected,
                                )
                              : Tg.text(
                                  14,
                                  color: textColor,
                                  weight: widget.selected
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: AnimatedOpacity(
                      duration: motion,
                      curve: TgMotion.easeOutQuint,
                      opacity: widget.selected ? 1.0 : 0.0,
                      child: AnimatedScale(
                        duration: motion,
                        curve: TgMotion.easeOutQuint,
                        scale: widget.selected ? 1.0 : 0.6,
                        child: Container(
                          height: 3,
                          decoration: BoxDecoration(
                            color: p.accentText,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(2),
                            ),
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

/// 复刻 Telegram 话题栏最左侧的分栏样式切换图标：顶部栏形态与左侧栏形态。
class _TopicsLayoutIconPainter extends CustomPainter {
  const _TopicsLayoutIconPainter(this.color, {required this.sidebarMode});
  final Color color;
  final bool sidebarMode;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final stroke = Paint()
      ..isAntiAlias = true
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(1.5, 3, s - 3, s - 6),
        const Radius.circular(4),
      ),
      stroke,
    );
    if (sidebarMode) {
      canvas.drawLine(
        Offset(s * 0.38, 3.5),
        Offset(s * 0.38, s - 3.5),
        stroke,
      );
    } else {
      canvas.drawLine(
        Offset(2, s * 0.46),
        Offset(s - 2, s * 0.46),
        stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_TopicsLayoutIconPainter old) =>
      old.color != color || old.sidebarMode != sidebarMode;
}
